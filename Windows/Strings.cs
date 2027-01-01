using System.Collections.Generic;
namespace Lanscaner {
  sealed partial class MainWindow {
    void ExtraLabels(){
      foreach(var line in new[]{
        "Нет подходящей частной сети Ethernet или Wi-Fi (/24…/30).|No matching private Ethernet or Wi-Fi network (/24…/30).|Kein passendes privates LAN oder WLAN (/24…/30).|Aucun réseau privé Ethernet ou Wi-Fi compatible (/24…/30).",
        "Проверить подключение|Test connection|Verbindung testen|Tester la connexion",
        "Удалить|Delete|Löschen|Supprimer",
        "Разрешить действия MCP в этой сети?|Allow MCP actions in this network?|MCP-Aktionen in diesem Netzwerk erlauben?|Autoriser les actions MCP sur ce réseau ?",
        "Тип MAC|MAC type|MAC-Typ|Type MAC",
        "Проверок|Checks|Prüfungen|Vérifications",
        "Уведомления|Notifications|Benachrichtigungen|Notifications",
        "Локальный|Local|Lokal|Local",
        "Глобальный|Global|Global|Global",
        "Кэш|Cache|Cache|Cache",
        "Свойства|Details|Details|Détails",
        "Приватные MAC|Private MACs|Private MACs|MAC privées",
        "Общие папки|Shared folders|Freigaben|Dossiers partagés",
        "Последний ответ|Last reply|Letzte Antwort|Dernière réponse",
        "Группа|Group|Gruppe|Groupe",
        "Этот ПК|This PC|Dieser PC|Ce PC",
        "Источник|Source|Quelle|Source",
        "Windows может использовать текущую учётную запись.|Windows may use your current account.|Windows kann Ihr aktuelles Konto verwenden.|Windows peut utiliser votre compte actuel.",
        "Доступ MCP для программ текущего пользователя к адресам, именам и сравнению снимков до отключения?|Share addresses, names and scan changes with local programs under your account until disabled?|Adressen, Namen und Scanänderungen bis zum Ausschalten für lokale Programme Ihres Kontos freigeben?|Partager les adresses, noms et changements avec les programmes de votre compte jusqu’à désactivation ?"
      }){
        var parts=line.Split('|');
        strings[parts[0]]=new Dictionary<string,string>{{"en",parts[1]},{"de",parts[2]},{"fr",parts[3]}};
      }
    }
  }
}
