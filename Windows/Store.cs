using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;

namespace Lanscaner {
  internal sealed class Store : IDisposable {
#if PORTABLE_TEST
    const string Library="libsqlite3.dylib";
#else
    const string Library="winsqlite3.dll";
#endif
    IntPtr db;
    [DllImport(Library, CallingConvention=CallingConvention.Cdecl,CharSet=CharSet.Unicode,ExactSpelling=true)]
    static extern int sqlite3_open16(string path,out IntPtr db);
    [DllImport(Library,CallingConvention=CallingConvention.Cdecl)]
    static extern int sqlite3_close(IntPtr db);
    [DllImport(Library,CallingConvention=CallingConvention.Cdecl)]
    static extern IntPtr sqlite3_errmsg16(IntPtr db);
    [DllImport(Library,CallingConvention=CallingConvention.Cdecl,CharSet=CharSet.Unicode,ExactSpelling=true)]
    static extern int sqlite3_prepare16_v2(IntPtr db,string sql,int length,out IntPtr statement,IntPtr tail);
    [DllImport(Library,CallingConvention=CallingConvention.Cdecl,CharSet=CharSet.Unicode,ExactSpelling=true)]
    static extern int sqlite3_bind_text16(IntPtr statement,int idx,string value,int bytes,IntPtr release);
    [DllImport(Library,CallingConvention=CallingConvention.Cdecl)]
    static extern int sqlite3_step(IntPtr statement);
    [DllImport(Library,CallingConvention=CallingConvention.Cdecl)]
    static extern IntPtr sqlite3_column_text16(IntPtr statement,int column);
    [DllImport(Library,CallingConvention=CallingConvention.Cdecl)]
    static extern int sqlite3_finalize(IntPtr statement);
    void Check(int rc) {
      if(rc!=0) throw new IOException(db==IntPtr.Zero?"SQLite "+rc:Marshal.PtrToStringUni(sqlite3_errmsg16(db)));
    }
    internal Store(string path) {
      try {
        Check(sqlite3_open16(path,out db));
        Query("PRAGMA busy_timeout=2500");
        Query("CREATE TABLE IF NOT EXISTS settings(k TEXT PRIMARY KEY,v TEXT NOT NULL)");
        Query("CREATE TABLE IF NOT EXISTS scans(id INTEGER PRIMARY KEY,scope TEXT NOT NULL,data TEXT NOT NULL)");
        Query("CREATE INDEX IF NOT EXISTS recent ON scans(scope,id)");
      } catch {Dispose();throw;}
    }
    List<string> Query(string sql,params string[] args) {
      if(db==IntPtr.Zero) throw new ObjectDisposedException("SQLite");
      var rows=new List<string>();
      IntPtr st;
      Check(sqlite3_prepare16_v2(db,sql,-1,out st,IntPtr.Zero));
      try {
        for(int i=0;i<args.Length;i++) Check(sqlite3_bind_text16(st,i+1,args[i],-1,new IntPtr(-1)));
        int rc;
        while((rc=sqlite3_step(st))==100) rows.Add(Marshal.PtrToStringUni(sqlite3_column_text16(st,0)));
        if(rc!=101) Check(rc);
        return rows;
      } finally {sqlite3_finalize(st);}
    }
    internal string Get(string key) {
      var rows=Query("SELECT v FROM settings WHERE k=?",key);
      return rows.Count==0?null:rows[0];
    }
    internal void Put(string key,string value) {
      Query("INSERT OR REPLACE INTO settings(k,v) VALUES(?,?)",key,value);
    }
    internal List<string> History(string scope,int limit=100) {
      return Query("SELECT data FROM scans WHERE scope=? ORDER BY id DESC LIMIT ?",scope,limit.ToString());
    }
    internal void Record(string scope,string data,string profiles) {
      Query("BEGIN IMMEDIATE");
      try {
        Put("profiles",profiles);
        Query("INSERT INTO scans(scope,data) VALUES(?,?)",scope,data);
        Query("DELETE FROM scans WHERE scope=? AND id NOT IN (SELECT id FROM scans WHERE scope=? ORDER BY id DESC LIMIT 100)",scope,scope);
        Query("COMMIT");
      } catch {Query("ROLLBACK");throw;}
    }
    public void Dispose() {if(db!=IntPtr.Zero) sqlite3_close(db);db=IntPtr.Zero;}
  }
}
