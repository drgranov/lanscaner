using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using Microsoft.VisualBasic.FileIO;
namespace Lanscaner {
  sealed partial class MainWindow {
    internal static Dictionary<string,string> ParseRegistry(Stream stream,int digits,int minimum) {
      var entries=new Dictionary<string,string>();
      using(var csv=new TextFieldParser(stream)) {
        csv.SetDelimiters(",");
        var headers=csv.ReadFields();
        if(headers==null || headers.Length<3 || headers[1]!="Assignment" || headers[2]!="Organization Name")throw new InvalidDataException();
        while(!csv.EndOfData) {
          var row=csv.ReadFields();
          if(row.Length<3 || row[1].Length!=digits || !row[1].All(Uri.IsHexDigit) || row[2]=="")continue;
          entries[row[1].ToUpperInvariant()]=row[2];
        }
      }
      if(entries.Count<minimum)throw new InvalidDataException("IEEE · "+entries.Count);
      return entries;
    }
  }
}
