#Requires AutoHotkey v2.0
; LockToggle - desktop button for the screen auto-lock (secure screensaver): ON/OFF, or OFF for three
; user-set durations (default 1 / 7 / 24 h), tray icon. While OFF it keeps the display on and the PC awake.
; Runs on AutoHotkey v2 (passes Smart App Control). Drawing: GDI+ flat API + UpdateLayeredWindow.
; Installs itself (--install), starts at logon (Task Scheduler + Run key), updates itself daily from GitHub windows-widgets.
#SingleInstance Off
#NoTrayIcon
Persistent
DetectHiddenWindows true
CoordMode "Mouse", "Screen"

global APP_NAME := "LockToggle", APP_TITLE := "Блокировка экрана", APP_VER := "3.13"
global RUN_KEY := "HKCU\Software\Microsoft\Windows\CurrentVersion\Run"
global UNINST_KEY := "HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\LockToggle"
global DESKTOP_KEY := "HKCU\Control Panel\Desktop"
global INSTALL_DIR := EnvGet("LOCALAPPDATA") "\Programs\LockToggle"
global INSTALLED_SCRIPT := INSTALL_DIR "\LockToggle.ahk"
global SETTINGS_DIR := A_AppData "\LockToggle"
global SETTINGS_FILE := SETTINGS_DIR "\settings.ini"
global DEFAULT_SLOTS := [60, 420, 1440]   ; timer buttons, minutes (1 h / 7 h / 24 h); each can be changed by right-click
global MAX_SLOT_MIN := 30 * 1440
global MAX_TR := 95
global BTN_NONE := -1, BTN_MAIN := 0, BTN_SLIDER := 4, BTN_LID := 5, BTN_FAST := 6
global BTN_UPD := 7, BTN_PREV := 8, BTN_NEXT := 9, BTN_TITLE := 10   ; update arrow; calendar: previous / next month, month title (= today)
global BTN_DISK := 11                                                 ; drive C row (click: Settings → Storage)
global BTN_LANG_LV := 12                                              ; language buttons LV / RU / ENG = 12 / 13 / 14
global BTN_EXT := 15, BTN_SND := 16, BTN_MIC := 17, BTN_BT := 18         ; folding block "Звук и Bluetooth": its header and three rows
global LANG := "ru"                                                 ; interface language: ru / lv / en (Cfg.Lang; see Tr)
; ---- week calendar (built in since 3.0; the separate WeekCalendar widget is removed on start) ----
global MONTHS := ["Январь", "Февраль", "Март", "Апрель", "Май", "Июнь", "Июль", "Август", "Сентябрь", "Октябрь", "Ноябрь", "Декабрь"]
global MONTHS_GEN := ["января", "февраля", "марта", "апреля", "мая", "июня", "июля", "августа", "сентября", "октября", "ноября", "декабря"]
global DOW := ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]
global DOW_LONG := ["понедельник", "вторник", "среда", "четверг", "пятница", "суббота", "воскресенье"]
global OLD_CAL_TITLE := "Календарь недель", OLD_CAL_TASK := "WindowsWidgets WeekCalendar"
global OLD_CAL_UNINST := "HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\WeekCalendar"
global TICKS_1601 := 504911232000000000
; ---- install / autostart / daily update (same in every widget) ----
global REPO_RAW := "https://raw.githubusercontent.com/777rigaoffice777-hash/windows-widgets/main/"
global UPDATE_URL := REPO_RAW APP_NAME "/" APP_NAME ".ahk"
; raw.githubusercontent.com keeps serving the old file for ~5 min after a push (its cache ignores "?t="), so the updater
; first asks the GitHub API for the newest commit and downloads the file of exactly that commit (always fresh).
global REPO_RAW_BASE := "https://raw.githubusercontent.com/777rigaoffice777-hash/windows-widgets/"
global REPO_API_HEAD := "https://api.github.com/repos/777rigaoffice777-hash/windows-widgets/commits/main"
global TASK_NAME := "WindowsWidgets " APP_NAME
global UPDATE_HOUR := 8            ; check GitHub once a day, from 08:00 (or at the first start after 08:00)
global MUTEX_HANDLE := 0
global FORCE_UPDATE_CHECK := false ; --update-check: check right away (for testing)

; ======================= entry point =======================
Main()

Main() {
    global MUTEX_HANDLE, FORCE_UPDATE_CHECK
    Cfg.Load(), SetLang(Cfg.Lang)          ; the install / uninstall questions below already speak the chosen language
    portable := false, wantUninstall := false, cmd := ""
    for a in A_Args {
        if (a = "--uninstall")
            wantUninstall := true
        else if (a = "--install")
            cmd := "install"
        else if (a = "--update-check")
            FORCE_UPDATE_CHECK := true
        else if (a = "--portable")
            portable := true
        else if (a = "--on")
            cmd := "on"
        else if (a = "--state")
            cmd := "state"
    }
    if wantUninstall {
        Uninstall(true)
        ExitApp
    }
    if (cmd = "on") {
        LockTurnOn()
        ExitApp
    }
    if (cmd = "state")
        ExitApp(LockIsOn() ? 1 : 0)
    if (cmd = "install") {                     ; silent install (used by install.ps1): no questions
        err := Install()
        if (err = "")
            Run('"' A_AhkPath '" "' INSTALLED_SCRIPT '"')
        ExitApp(err = "" ? 0 : 1)
    }

    if (!portable && A_ScriptFullPath != INSTALLED_SCRIPT) {
        r := MsgBox(Tr("@install_ask"), Tr(APP_TITLE), "YesNoCancel Icon?")
        if (r = "Cancel")
            ExitApp
        if (r = "Yes") {
            err := Install()
            if (err = "") {
                Run('"' A_AhkPath '" "' INSTALLED_SCRIPT '"')
                MsgBox(Tr("@install_done"), Tr(APP_TITLE), "Iconi")
            } else
                MsgBox(Tr("@install_fail", err), Tr(APP_TITLE), "Iconx")
            ExitApp
        }
    }

    MUTEX_HANDLE := DllCall("CreateMutex", "Ptr", 0, "Int", 1, "Str", "Local\LockToggle.SingleInstance", "Ptr")
    if (A_LastError = 183)   ; ERROR_ALREADY_EXISTS
        ExitApp
    SafeStart(Widget)
}

; ======================= Windows setting =======================
SPI_Get(action) {
    v := 0
    DllCall("SystemParametersInfo", "UInt", action, "UInt", 0, "Int*", &v, "UInt", 0)
    return v
}
SPI_Set(action, param) => DllCall("SystemParametersInfo", "UInt", action, "UInt", param, "Ptr", 0, "UInt", 3)

ExpandEnv(s) {
    buf := Buffer(2048 * 2)
    DllCall("ExpandEnvironmentStrings", "Str", s, "Ptr", buf, "UInt", 2048)
    return StrGet(buf)
}

ScreenSaverExe() => Trim(RegRead(DESKTOP_KEY, "SCRNSAVE.EXE", ""))

LockIsOn() {
    exe := ScreenSaverExe()
    return SPI_Get(0x10) != 0 && SPI_Get(0x76) != 0 && exe != "" && FileExist(ExpandEnv(exe)) != ""
}

LockTimeoutMinutes() {
    s := SPI_Get(0x0E)
    return s <= 0 ? 0 : Max(1, (s + 59) // 60)
}

LockTurnOn() {
    exe := ScreenSaverExe()
    if (exe = "" || !FileExist(ExpandEnv(exe)))
        RegWrite(A_WinDir "\system32\scrnsave.scr", "REG_SZ", DESKTOP_KEY, "SCRNSAVE.EXE")
    if (SPI_Get(0x0E) <= 0)
        SPI_Set(0x0F, 300)
    SPI_Set(0x77, 1)   ; SPI_SETSCREENSAVESECURE
    SPI_Set(0x11, 1)   ; SPI_SETSCREENSAVEACTIVE
    LockReleaseAwake()
}

LockTurnOff() {
    SPI_Set(0x11, 0)
    LockKeepAwake()
}

LockKeepAwake() => DllCall("SetThreadExecutionState", "UInt", 0x80000003)
LockReleaseAwake() => DllCall("SetThreadExecutionState", "UInt", 0x80000000)

; ======================= install / autostart / daily update (same block in every widget) =======================
CloseOtherInstances() {
    me := DllCall("GetCurrentProcessId")
    while ProcessExist(APP_NAME ".exe") {           ; the old C# build
        ProcessClose(APP_NAME ".exe")
        Sleep 200
        if (A_Index > 20)
            break
    }
    for h in WinGetList(APP_TITLE " ahk_class AutoHotkeyGUI") {
        pid := WinGetPID(h)
        if (pid != me) {
            ProcessClose(pid)
            ProcessWaitClose(pid, 5)
        }
    }
}

Install() {
    try {
        CloseOtherInstances()
        DirCreate(INSTALL_DIR)
        if (A_ScriptFullPath != INSTALLED_SCRIPT)
            FileCopy(A_ScriptFullPath, INSTALLED_SCRIPT, 1)
        try FileDelete(INSTALL_DIR "\" APP_NAME ".exe")   ; leftover of the C# build
        SetAutostart(true)
        RegWrite(APP_TITLE, "REG_SZ", UNINST_KEY, "DisplayName")
        RegWrite(APP_VER, "REG_SZ", UNINST_KEY, "DisplayVersion")
        RegWrite("windows-widgets", "REG_SZ", UNINST_KEY, "Publisher")
        RegWrite(A_AhkPath, "REG_SZ", UNINST_KEY, "DisplayIcon")
        RegWrite(INSTALL_DIR, "REG_SZ", UNINST_KEY, "InstallLocation")
        RegWrite('"' A_AhkPath '" "' INSTALLED_SCRIPT '" --uninstall', "REG_SZ", UNINST_KEY, "UninstallString")
        RegWrite(1, "REG_DWORD", UNINST_KEY, "NoModify")
        RegWrite(1, "REG_DWORD", UNINST_KEY, "NoRepair")
        RegWrite(64, "REG_DWORD", UNINST_KEY, "EstimatedSize")
        return ""
    } catch as e
        return e.Message
}

XmlEsc(s) => StrReplace(StrReplace(StrReplace(StrReplace(StrReplace(s, "&", "&amp;"), "<", "&lt;"), ">", "&gt;"), '"', "&quot;"), "'", "&apos;")

TaskFolder() {
    svc := ComObject("Schedule.Service")
    svc.Connect()
    return svc.GetFolder("\")
}

TaskExists() {
    try {
        TaskFolder().GetTask(TASK_NAME)
        return true
    }
    return false
}

; Task Scheduler "at logon" starts within seconds after logon; the Run key is processed last (1-2 minutes later).
; No admin rights needed: the task belongs to the current user and runs with normal rights.
RegisterLogonTask() {
    user := EnvGet("USERDOMAIN") "\" A_UserName
    xml := '<?xml version="1.0" encoding="UTF-16"?>'
        . '<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">'
        . '<RegistrationInfo><Description>' XmlEsc(APP_TITLE) ' - start at logon (windows-widgets)</Description></RegistrationInfo>'
        . '<Triggers><LogonTrigger><Enabled>true</Enabled><UserId>' XmlEsc(user) '</UserId></LogonTrigger></Triggers>'
        . '<Principals><Principal id="Author"><UserId>' XmlEsc(user) '</UserId><LogonType>InteractiveToken</LogonType>'
        . '<RunLevel>LeastPrivilege</RunLevel></Principal></Principals>'
        . '<Settings><MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>'
        . '<DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries><StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>'
        . '<ExecutionTimeLimit>PT0S</ExecutionTimeLimit><Priority>4</Priority>'
        . '<AllowStartOnDemand>true</AllowStartOnDemand><Enabled>true</Enabled></Settings>'
        . '<Actions Context="Author"><Exec><Command>' XmlEsc(A_AhkPath) '</Command>'
        . '<Arguments>' XmlEsc('"' INSTALLED_SCRIPT '"') '</Arguments></Exec></Actions></Task>'
    TaskFolder().RegisterTask(TASK_NAME, xml, 6, "", "", 3)   ; 6 = create or update, 3 = interactive token
}

DeleteLogonTask() {
    try TaskFolder().DeleteTask(TASK_NAME, 0)
}

IsAutostart() => RegRead(RUN_KEY, APP_NAME, "") != ""

; Both the Run key (always works) and the logon task (fast). The second copy to start exits (single-instance mutex).
SetAutostart(on) {
    target := FileExist(INSTALLED_SCRIPT) ? INSTALLED_SCRIPT : A_ScriptFullPath
    if on {
        RegWrite('"' A_AhkPath '" "' target '"', "REG_SZ", RUN_KEY, APP_NAME)
        if (target = INSTALLED_SCRIPT)
            try RegisterLogonTask()
    } else {
        if IsAutostart()
            RegDelete(RUN_KEY, APP_NAME)
        DeleteLogonTask()
    }
}

class Updater {
    static Start() {
        if (A_ScriptFullPath != INSTALLED_SCRIPT)
            return
        if (IsAutostart() && !TaskExists())    ; installs made before the logon task existed
            try RegisterLogonTask()
        if FORCE_UPDATE_CHECK
            SetTimer(ObjBindMethod(this, "Check"), -3000)
        SetTimer(ObjBindMethod(this, "Tick"), -60000)        ; a minute after start
        SetTimer(ObjBindMethod(this, "Tick"), 600000)        ; then every 10 minutes
    }

    static Tick() {
        if (A_Hour < UPDATE_HOUR)
            return
        if (Cfg.LastUpdateCheck = Integer(FormatTime(, "yyyyMMdd")))
            return
        this.Check()
    }

    ; Downloads the widget from GitHub; installs it and restarts when the version there is newer.
    ; Returns (only when nothing was installed): "offline" | "bad" | "latest".
    ; Address of the newest file: pinned to the newest commit when the GitHub API answers, else the branch address.
    static LatestUrl() {
        try {
            r := ComObject("WinHttp.WinHttpRequest.5.1")
            r.SetTimeouts(5000, 5000, 5000, 10000)
            r.Open("GET", REPO_API_HEAD, false)
            r.SetRequestHeader("Accept", "application/vnd.github.sha")
            r.SetRequestHeader("User-Agent", "windows-widgets")
            r.Send()
            sha := Trim(r.ResponseText)
            if (r.Status = 200 && RegExMatch(sha, "^[0-9a-f]{40}$"))
                return REPO_RAW_BASE sha "/" APP_NAME "/" APP_NAME ".ahk"
        }
        return UPDATE_URL "?t=" A_TickCount
    }

    static Check(*) {
        tmp := A_Temp "\" APP_NAME "-update.ahk"
        try {
            try FileDelete(tmp)
            Download(this.LatestUrl(), tmp)
            txt := FileRead(tmp, "UTF-8")
        } catch
            return "offline"                         ; no internet: next try in 10 minutes
        Cfg.LastUpdateCheck := Integer(FormatTime(, "yyyyMMdd"))
        Cfg.Save()
        if (SubStr(txt, 1, 23) != "#Requires AutoHotkey v2"
            || !InStr(txt, 'APP_NAME := "' APP_NAME '"')
            || !RegExMatch(txt, 'APP_VER := "(\d+(?:\.\d+)*)"', &m))
            return "bad"
        this.RemoteVer := m[1]
        if (VerCompare(m[1], APP_VER) <= 0)
            return "latest"
        if (RunWait('"' A_AhkPath '" /ErrorStdOut /validate "' tmp '"', , "Hide") != 0)
            return "bad"                             ; broken file on GitHub: keep the current version
        FileCopy(tmp, INSTALLED_SCRIPT, 1)
        try RegWrite(m[1], "REG_SZ", UNINST_KEY, "DisplayVersion")
        try {
            DirCreate(SETTINGS_DIR)
            f := FileOpen(SETTINGS_DIR "\updated.txt", "w", "UTF-8-RAW"), f.Write(m[1]), f.Close()
        }
        if MUTEX_HANDLE
            DllCall("CloseHandle", "Ptr", MUTEX_HANDLE)
        Reload()
        return "updated"                             ; the new version is starting; the caller says nothing more
    }

    static RemoteVer := ""

    ; The arrow next to the version: check GitHub right now. The answer always comes as a window on top of everything
    ; (a tray notice is easy to miss or may be switched off), with the date and time of the check (Jan, 02.12.2026).
    static Manual(*) {
        if (A_ScriptFullPath != INSTALLED_SCRIPT) {
            MsgBox(Tr("@upd_only_installed"), Tr(APP_TITLE), "Icon!")
            return
        }
        Log("обновление вручную: проверяю GitHub")
        Widget.updBusy := true, Widget.Render()
        this.RemoteVer := ""
        try {                                        ; the new version (after Reload) reports the result itself
            DirCreate(SETTINGS_DIR)
            f := FileOpen(SETTINGS_DIR "\manual-update.txt", "w", "UTF-8-RAW"), f.Write(APP_VER), f.Close()
        }
        r := this.Check()                            ; when there is a newer version, it installs and restarts here
        Log("обновление вручную: " r (this.RemoteVer != "" ? " (на GitHub " this.RemoteVer ")" : ""))
        if (r = "updated")
            return
        try FileDelete(SETTINGS_DIR "\manual-update.txt")
        Widget.updBusy := false, Widget.Render()
        when := Tr("{1} в {2}", FormatTime(, "dd.MM.yyyy"), FormatTime(, "HH:mm:ss"))
        if (r = "latest")
            MsgBox(Tr("@upd_latest", APP_VER, this.RemoteVer, when), Tr(APP_TITLE), 0x40040)   ; MB_ICONINFORMATION | MB_TOPMOST
        else if (r = "offline")
            MsgBox(Tr("@upd_offline", when, APP_VER), Tr(APP_TITLE), 0x40030)                  ; MB_ICONWARNING | MB_TOPMOST
        else
            MsgBox(Tr("@upd_badfile", APP_VER, when), Tr(APP_TITLE), 0x40030)
    }

    ; After a restart caused by the arrow: say from which version to which, with the time (window on top).
    static ReportManualUpdate(newVer) {
        p := SETTINGS_DIR "\manual-update.txt"
        if !FileExist(p)
            return false
        old := ""
        try old := Trim(FileRead(p, "UTF-8"))
        try FileDelete(p)
        if (newVer = "")
            return false
        when := Tr("{1} в {2}", FormatTime(, "dd.MM.yyyy"), FormatTime(, "HH:mm:ss"))
        msg := Tr("@upd_done", newVer, old != "" ? Tr("@upd_was", old) : "", when)
        SetTimer(() => MsgBox(msg, Tr(APP_TITLE), 0x40040), -500)
        return true
    }

    ; Version we were just updated to ("" if none); the marker is removed.
    static TakeUpdatedMarker() {
        p := SETTINGS_DIR "\updated.txt"
        if !FileExist(p)
            return ""
        v := ""
        try v := Trim(FileRead(p, "UTF-8"))
        try FileDelete(p)
        return v
    }
}

Uninstall(ask) {
    if (ask && MsgBox(Tr("@uninst_ask"), Tr(APP_TITLE), "YesNo Icon?") != "Yes")
        return
    CloseOtherInstances()
    try LockTurnOn()
    try SetAutostart(false)
    try RegDeleteKey(UNINST_KEY)
    try DirDelete(SETTINGS_DIR, true)
    if DirExist(INSTALL_DIR)
        Run(A_ComSpec ' /c ping -n 3 127.0.0.1 >nul & rd /s /q "' INSTALL_DIR '"', , "Hide")
    if ask
        MsgBox(Tr("@uninst_done"), Tr(APP_TITLE), "Iconi")
}

; ======================= interface languages: ru (source) / lv / en (3.8, Jan 11.12.2026) =======================
; Every text the user sees goes through Tr(): Tr("русский текст", args*) or Tr("@id", args*) for long messages.
; {1}, {2}… in the text are filled with args. A text missing from the table stays Russian. The log stays Russian (it is for us).
SetLang(code) {
    global LANG
    LANG := (code = "ru" || code = "lv" || code = "en") ? code : DetectLang()
}

; No choice saved yet: the language of Windows (Latvian / Russian), otherwise English.
DetectLang() {
    id := DllCall("GetUserDefaultUILanguage", "UShort") & 0x3FF     ; primary language id
    return id = 0x26 ? "lv" : id = 0x19 ? "ru" : "en"
}

Tr(key, args*) {
    static tabs := 0
    if !tabs
        tabs := I18nTables()
    s := key
    if (SubStr(key, 1, 1) = "@") {                   ; long message: [ru, lv, en]
        if tabs.Has(key)
            s := tabs[key][LANG = "lv" ? 2 : LANG = "en" ? 3 : 1]
    } else if (LANG != "ru" && tabs.Has(key))        ; short text, the Russian text is the key: [lv, en]
        s := tabs[key][LANG = "lv" ? 1 : 2]
    return args.Length ? Format(s, args*) : s
}

I18nTables() {
    t := Map()
    ; ---- short texts: Russian → [Latvian, English] ----
    t["Блокировка экрана"] := ["Ekrāna bloķēšana", "Screen lock"]
    t["{1} мин"] := ["{1} min", "{1} min"]
    t["{1} ч"] := ["{1} st.", "{1} h"]
    t["{1} в {2}"] := ["{1} plkst. {2}", "{1} at {2}"]
    t["Ничего не делать"] := ["Neko nedarīt", "Do nothing"]
    t["Сон"] := ["Miega režīms", "Sleep"]
    t["Гибернация"] := ["Hibernēt", "Hibernate"]
    t["Выключить"] := ["Izslēgt", "Shut down"]
    t["Выключить полностью"] := ["Izslēgt pilnībā", "Shut down fully"]
    t["Выключить (не полностью)"] := ["Izslēgt (ne pilnībā)", "Shut down (not fully)"]
    t["сеть: {1}, батарея: {2}"] := ["tīkls: {1}, akumulators: {2}", "plugged in: {1}, battery: {2}"]
    t["Крышка:"] := ["Vāks:", "Lid:"]
    t["Быстрый запуск:"] := ["Ātrā startēšana:", "Fast startup:"]
    t["включён"] := ["ieslēgta", "on"]
    t["выключен"] := ["izslēgta", "off"]
    t["Включён"] := ["Ieslēgta", "On"]
    t["Выключен"] := ["Izslēgta", "Off"]
    t["Быстрый запуск Windows:"] := ["Windows ātrā startēšana:", "Windows fast startup:"]
    t["Быстрый запуск Windows: {1}"] := ["Windows ātrā startēšana: {1}", "Windows fast startup: {1}"]
    t["(задано групповой политикой)"] := ["(noteikts ar grupas politiku)", "(set by group policy)"]
    t["(в настройке включён, но гибернация выключена — не действует)"] := ["(iestatījumā ieslēgta, bet hibernācija izslēgta — nedarbojas)", "(on in settings, but hibernation is off — no effect)"]
    t["Что делать при закрытии крышки:"] := ["Ko darīt, aizverot vāku:", "When the lid is closed:"]
    t["включена"] := ["ieslēgta", "on"]
    t["выключена до {1}"] := ["izslēgta līdz {1}", "off until {1}"]
    t["выключена без срока"] := ["izslēgta bez termiņa", "off, no time limit"]
    t["Показать поверх окон"] := ["Rādīt virs logiem", "Show on top"]
    t["Выключить блокировку (без срока)"] := ["Izslēgt bloķēšanu (bez termiņa)", "Turn the lock off (no time limit)"]
    t["Включить блокировку"] := ["Ieslēgt bloķēšanu", "Turn the lock on"]
    t["Снять на {1}"] := ["Izslēgt uz {1}", "Off for {1}"]
    t["Закрыть кнопку (до следующего входа)"] := ["Aizvērt logrīku (līdz nākamajai pieteikšanās reizei)", "Close the widget (until next sign-in)"]
    t["Календарь: сегодня"] := ["Kalendārs: šodiena", "Calendar: today"]
    t["Проверить обновление (версия {1})"] := ["Pārbaudīt atjauninājumu (versija {1})", "Check for update (version {1})"]
    t["Включить блокировку сейчас"] := ["Ieslēgt bloķēšanu tagad", "Turn the lock on now"]
    t["Снять блокировку без срока"] := ["Izslēgt bloķēšanu bez termiņa", "Turn the lock off, no time limit"]
    t[" (непрозрачный)"] := [" (necaurspīdīgs)", " (opaque)"]
    t[" (почти невидимый)"] := [" (gandrīz neredzams)", " (almost invisible)"]
    t["Плавно: Ctrl + колесо мыши"] := ["Vienmērīgi: Ctrl + peles ritenītis", "Smoothly: Ctrl + mouse wheel"]
    t["Прозрачность фона"] := ["Fona caurspīdīgums", "Background transparency"]
    t["Кнопка {1}: {2} — изменить…"] := ["Poga {1}: {2} — mainīt…", "Button {1}: {2} — change…"]
    t["Вернуть {1} / {2} / {3}"] := ["Atjaunot {1} / {2} / {3}", "Reset to {1} / {2} / {3}"]
    t["Подсказка: правая кнопка мыши по кнопке времени"] := ["Padoms: labā peles poga uz laika pogas", "Tip: right-click a time button"]
    t["Время кнопок"] := ["Pogu laiki", "Button times"]
    t["Включать блокировку после перезагрузки"] := ["Ieslēgt bloķēšanu pēc restartēšanas", "Turn the lock on after a restart"]
    t["Поверх всех окон"] := ["Virs visiem logiem", "Always on top"]
    t["Запускать вместе с Windows"] := ["Palaist kopā ar Windows", "Start with Windows"]
    t["Закрыть (до следующего входа в Windows)"] := ["Aizvērt (līdz nākamajai pieteikšanās reizei Windows)", "Close (until next Windows sign-in)"]
    t["Удалить с компьютера…"] := ["Noņemt no datora…", "Remove from this PC…"]
    t["Блокировка экрана — кнопка {1}"] := ["Ekrāna bloķēšana — poga {1}", "Screen lock — button {1}"]
    t["Кнопка {1} сейчас снимает блокировку на {2}."] := ["Poga {1} pašlaik izslēdz bloķēšanu uz {2}.", "Button {1} now turns the lock off for {2}."]
    t["На сколько снимать:"] := ["Uz cik ilgu izslēgt:", "Turn off for:"]
    t["минуты"] := ["minūtes", "minutes"]
    t["часы"] := ["stundas", "hours"]
    t["ОК"] := ["Labi", "OK"]
    t["Отмена"] := ["Atcelt", "Cancel"]
    t["Введите число больше нуля."] := ["Ievadiet skaitli, kas lielāks par nulli.", "Enter a number greater than zero."]
    t["Не больше 30 дней (720 часов)."] := ["Ne vairāk kā 30 dienas (720 stundas).", "No more than 30 days (720 hours)."]
    t["Блокировка вкл."] := ["Bloķēšana iesl.", "Lock on"]
    t["Блокировка выкл."] := ["Bloķēšana izsl.", "Lock off"]
    t["Пароль после {1} мин простоя"] := ["Parole pēc {1} min dīkstāves", "Password after {1} min idle"]
    t["Пароль после простоя"] := ["Parole pēc dīkstāves", "Password after idle time"]
    t["Выкл. ещё {1}"] := ["Izsl. vēl {1}", "Off for {1} more"]
    t["Вернётся в {1}"] := ["Atgriezīsies plkst. {1}", "Back at {1}"]
    t["Вернётся завтра в {1}"] := ["Atgriezīsies rīt plkst. {1}", "Back tomorrow at {1}"]
    t["Вернётся {1} в {2}"] := ["Atgriezīsies {1} plkst. {2}", "Back on {1} at {2}"]
    t["Без срока · нажмите, чтобы включить"] := ["Bez termiņa · nospiediet, lai ieslēgtu", "No time limit · click to turn on"]
    t["Снять на:"] := ["Izslēgt uz:", "Off for:"]
    t["Диск C:"] := ["Disks C:", "Drive C:"]
    t["нет данных"] := ["nav datu", "no data"]
    t["{1} / {2} ГБ"] := ["{1} / {2} GB", "{1} / {2} GB"]
    t["Неделя {1}"] := ["{1}. nedēļa", "Week {1}"]
    t["Нед"] := ["Ned.", "Wk"]
    t["Звук и Bluetooth"] := ["Skaņa un Bluetooth", "Sound and Bluetooth"]
    t["Звук:"] := ["Skaņa:", "Sound:"]
    t["Микрофон:"] := ["Mikrofons:", "Microphone:"]
    t["нет устройств"] := ["nav ierīču", "no devices"]
    t["нет адаптера"] := ["nav adaptera", "no adapter"]
    t["Куда выводить звук:"] := ["Kur atskaņot skaņu:", "Play sound through:"]
    t["Какой микрофон использовать:"] := ["Kuru mikrofonu izmantot:", "Which microphone to use:"]
    t["Параметры звука…"] := ["Skaņas iestatījumi…", "Sound settings…"]
    t["Параметры Bluetooth…"] := ["Bluetooth iestatījumi…", "Bluetooth settings…"]
    t["Устройства:"] := ["Ierīces:", "Devices:"]
    t["{1} — подключено"] := ["{1} — savienots", "{1} — connected"]
    t["(нет сопряжённых устройств)"] := ["(nav pārī savienotu ierīču)", "(no paired devices)"]
    t["(в этом компьютере нет Bluetooth)"] := ["(šajā datorā nav Bluetooth)", "(this PC has no Bluetooth)"]
    t["подключаю…"] := ["savienoju…", "connecting…"]
    t["отключаю…"] := ["atvienoju…", "disconnecting…"]
    ; ---- long messages: id → [Russian, Latvian, English] ----
    t["@install_ask"] := ["Установить кнопку «Блокировка экрана» на этот компьютер?`n`nОна скопируется в вашу папку программ и будет сама запускаться при входе в Windows.`n`n«Нет» — просто открыть без установки."
        , "Instalēt “Ekrāna bloķēšanu” šajā datorā?`n`nTā tiks nokopēta jūsu programmu mapē un pati palaidīsies, piesakoties Windows.`n`n“Nē” — vienkārši atvērt bez instalēšanas."
        , "Install “Screen lock” on this PC?`n`nIt will be copied to your programs folder and will start by itself when you sign in to Windows.`n`n“No” — just open it without installing."]
    t["@install_done"] := ["Готово. Кнопка установлена и будет запускаться вместе с Windows.`n`nПеретаскивайте её мышкой за край. Настройки — правой кнопкой мыши."
        , "Gatavs. Logrīks instalēts un palaidīsies kopā ar Windows.`n`nPārvietojiet to ar peli aiz malas. Iestatījumi — ar labo peles pogu."
        , "Done. The widget is installed and will start with Windows.`n`nDrag it by its edge with the mouse. Settings: right mouse button."]
    t["@install_fail"] := ["Не удалось установить:`n{1}", "Neizdevās instalēt:`n{1}", "Could not install:`n{1}"]
    t["@upd_only_installed"] := ["Обновление работает только у установленного виджета.", "Atjaunināšana darbojas tikai instalētam logrīkam.", "Updating works only for the installed widget."]
    t["@upd_latest"] := ["Новых версий нет.`n`nУ вас версия {1}, на GitHub последняя — {2}.`nПроверено {3}."
        , "Jaunu versiju nav.`n`nJums ir versija {1}, jaunākā GitHub — {2}.`nPārbaudīts {3}."
        , "No new versions.`n`nYou have version {1}, the latest on GitHub is {2}.`nChecked {3}."]
    t["@upd_offline"] := ["Проверить не удалось: нет связи с GitHub.`n`nПопытка {1}. У вас версия {2}.`nПроверьте интернет и нажмите стрелку ещё раз."
        , "Neizdevās pārbaudīt: nav savienojuma ar GitHub.`n`nMēģinājums {1}. Jums ir versija {2}.`nPārbaudiet interneta savienojumu un nospiediet bultiņu vēlreiz."
        , "Could not check: no connection to GitHub.`n`nAttempt {1}. You have version {2}.`nCheck the internet connection and click the arrow again."]
    t["@upd_badfile"] := ["На GitHub лежит файл, который не прошёл проверку, поэтому он не установлен.`n`nОставлена ваша версия {1}. Проверено {2}."
        , "GitHub esošais fails neizturēja pārbaudi, tāpēc tas netika instalēts.`n`nAtstāta jūsu versija {1}. Pārbaudīts {2}."
        , "The file on GitHub did not pass the check, so it was not installed.`n`nYour version {1} is kept. Checked {2}."]
    t["@upd_done"] := ["Установлена новая версия {1}{2}.`n`nОбновлено с GitHub {3}.", "Instalēta jaunā versija {1}{2}.`n`nAtjaunināts no GitHub {3}.", "New version {1} installed{2}.`n`nUpdated from GitHub {3}."]
    t["@upd_was"] := [" (была {1})", " (bija {1})", " (was {1})"]
    t["@uninst_ask"] := ["Удалить кнопку «Блокировка экрана» с этого компьютера?`n`nАвтоблокировка экрана будет включена."
        , "Noņemt “Ekrāna bloķēšanu” no šī datora?`n`nAutomātiskā ekrāna bloķēšana tiks ieslēgta."
        , "Remove “Screen lock” from this PC?`n`nAutomatic screen lock will be turned on."]
    t["@uninst_done"] := ["Кнопка удалена, автоблокировка включена.", "Logrīks noņemts, automātiskā bloķēšana ieslēgta.", "The widget is removed, automatic lock is on."]
    t["@lidtask_ask"] := ["Крышка: «Выключить полностью».`n`nWindows выключает ноутбук по крышке, только пока экран включён. Если экран уже успел погаснуть сам, ноутбук с закрытой крышкой остаётся в ждущем режиме, иногда на часы.`n`nПоставить защиту, чтобы закрытая крышка выключала ноутбук всегда?`nWindows один раз спросит разрешение администратора."
        , "Vāks: “Izslēgt pilnībā”.`n`nWindows izslēdz klēpjdatoru, aizverot vāku, tikai kamēr ekrāns ir ieslēgts. Ja ekrāns jau pats ir nodzisis, klēpjdators ar aizvērtu vāku paliek gaidstāves režīmā, dažreiz stundām ilgi.`n`nUzstādīt aizsardzību, lai aizvērts vāks vienmēr izslēgtu klēpjdatoru?`nWindows vienreiz prasīs administratora atļauju."
        , "Lid: “Shut down fully”.`n`nWindows shuts the laptop down on lid close only while the screen is on. If the screen has already turned off by itself, the laptop with the lid closed stays in standby, sometimes for hours.`n`nInstall a safeguard so that closing the lid always shuts the laptop down?`nWindows will ask for administrator permission once."]
    t["@lidtask_ok"] := ["Защита крышки поставлена: закрытая крышка выключает ноутбук всегда.", "Vāka aizsardzība uzstādīta: aizvērts vāks vienmēr izslēdz klēpjdatoru.", "Lid safeguard installed: closing the lid always shuts the laptop down."]
    t["@lidtask_fail"] := ["Защита крышки не поставлена. Ещё раз: строка «Крышка» → «Выключить полностью».", "Vāka aizsardzība nav uzstādīta. Vēlreiz: rinda “Vāks” → “Izslēgt pilnībā”.", "Lid safeguard not installed. To try again: the “Lid” row → “Shut down fully”."]
    t["@tray_updated"] := ["Обновлено до версии {1}", "Atjaunināts uz versiju {1}", "Updated to version {1}"]
    t["@tray_relocked"] := ["Блокировка снова включена после перезагрузки.", "Pēc restartēšanas bloķēšana atkal ieslēgta.", "The lock is on again after the restart."]
    t["@lid_policy_ask"] := ["Действие крышки закреплено политикой Windows, поэтому обычная настройка не действует.`n`nСнять закрепление и записать «{1}» напрямую?`n`nWindows спросит разрешение администратора. Если Windows ещё помнит старое закрепление, новое действие заработает после перезагрузки."
        , "Vāka darbību nosaka Windows politika, tāpēc parastais iestatījums nedarbojas.`n`nNoņemt šo ierobežojumu un ierakstīt “{1}” tieši?`n`nWindows prasīs administratora atļauju. Ja Windows vēl atceras veco ierobežojumu, jaunā darbība sāks darboties pēc restartēšanas."
        , "The lid action is pinned by a Windows policy, so the normal setting has no effect.`n`nRemove the pin and write “{1}” directly?`n`nWindows will ask for administrator permission. If Windows still remembers the old pin, the new action will work after a restart."]
    t["@lid_written"] := ["Крышка: «{1}» записано. Если Windows ещё помнит старое закрепление, заработает после перезагрузки.", "Vāks: “{1}” ierakstīts. Ja Windows vēl atceras veco ierobežojumu, tas sāks darboties pēc restartēšanas.", "Lid: “{1}” written. If Windows still remembers the old pin, it will work after a restart."]
    t["@lid_pending"] := ["Крышка: «{1}» записано. Заработает после перезагрузки компьютера, до неё крышка работает по-старому."
        , "Vāks: “{1}” ierakstīts. Sāks darboties pēc datora restartēšanas, līdz tam vāks darbojas kā iepriekš."
        , "Lid: “{1}” written. It will work after the computer restarts; until then the lid works as before."]
    t["↻ заработает после перезагрузки компьютера"] := ["↻ sāks darboties pēc datora restartēšanas", "↻ will work after the computer restarts"]
    t["@lid_rejected"] := ["Windows не приняла настройку «{1}».", "Windows nepieņēma iestatījumu “{1}”.", "Windows did not accept the setting “{1}”."]
    t["@lid_rejected_policy"] := ["`n`nЗакрепление политикой осталось (разрешение администратора не дали?).", "`n`nPolitikas ierobežojums palika (administratora atļauja netika dota?).", "`n`nThe policy pin remains (administrator permission not given?)."]
    t["@lid_nothing"] := ["Крышка: «Ничего не делать». Блокировка снята без срока.", "Vāks: “Neko nedarīt”. Bloķēšana izslēgta bez termiņa.", "Lid: “Do nothing”. The lock is off with no time limit."]
    t["@fs_on_ask"] := ["Включить «Быстрый запуск» Windows?`n`nКомпьютер будет загружаться быстрее, но «Выключить» перестанет выключать его полностью: часть системы сохраняется на диск."
        , "Ieslēgt Windows “Ātro startēšanu”?`n`nDators ielādēsies ātrāk, bet “Izslēgt” vairs neizslēgs to pilnībā: daļa sistēmas tiek saglabāta diskā."
        , "Turn on Windows “Fast startup”?`n`nThe computer will start faster, but “Shut down” will no longer shut it down fully: part of the system is saved to disk."]
    t["@fs_need_hib"] := ["`n`nДля этого будет включена и гибернация (файл hiberfil.sys на диске C).", "`n`nŠim nolūkam tiks ieslēgta arī hibernācija (fails hiberfil.sys diskā C).", "`n`nHibernation will be turned on for this too (file hiberfil.sys on drive C)."]
    t["@fs_off_ask"] := ["Отключить «Быстрый запуск» Windows?`n`nТогда «Выключить» (и закрытие крышки с действием «Выключить») выключает ноутбук полностью."
        , "Izslēgt Windows “Ātro startēšanu”?`n`nTad “Izslēgt” (un vāka aizvēršana ar darbību “Izslēgt”) izslēgs klēpjdatoru pilnībā."
        , "Turn off Windows “Fast startup”?`n`nThen “Shut down” (and closing the lid with the action “Shut down”) shuts the laptop down fully."]
    t["@bt_on"] := ["включён", "ieslēgts", "on"]
    t["@bt_off"] := ["выключен", "izslēgts", "off"]
    t["@bt_menu_on"] := ["Включён", "Ieslēgts", "On"]
    t["@bt_menu_off"] := ["Выключен", "Izslēgts", "Off"]
    t["@bt_fail"] := ["Bluetooth не переключился: Windows не выполнила команду.", "Bluetooth netika pārslēgts: Windows neizpildīja komandu.", "Bluetooth did not switch: Windows did not carry out the command."]
    t["@bt_dev_fail"] := ["«{1}»: драйвер звука не принял команду. Открываю параметры Bluetooth.", "“{1}”: skaņas draiveris nepieņēma komandu. Atveru Bluetooth iestatījumus.", "“{1}”: the sound driver did not take the command. Opening Bluetooth settings."]
    t["@bt_dev_noconn"] := ["«{1}» не подключается. Проверьте, что устройство включено и находится рядом.", "“{1}” nesavienojas. Pārbaudiet, vai ierīce ir ieslēgta un atrodas tuvumā.", "“{1}” does not connect. Check that the device is switched on and nearby."]
    t["@snd_fail"] := ["Windows не переключила звук на «{1}».", "Windows nepārslēdza skaņu uz “{1}”.", "Windows did not switch the sound to “{1}”."]
    t["@uac_note"] := ["`n`nWindows спросит разрешение администратора.", "`n`nWindows prasīs administratora atļauju.", "`n`nWindows will ask for administrator permission."]
    t["@fs_on_done"] := ["«Быстрый запуск» включён.", "“Ātrā startēšana” ieslēgta.", "“Fast startup” is on."]
    t["@fs_off_done"] := ["«Быстрый запуск» отключён: выключение теперь полное.", "“Ātrā startēšana” izslēgta: tagad izslēgšana ir pilnīga.", "“Fast startup” is off: shutting down is now full."]
    t["@fs_fail"] := ["Не получилось (разрешение администратора не дали?).`n`nСейчас «Быстрый запуск» {1}.", "Neizdevās (administratora atļauja netika dota?).`n`nPašlaik “Ātrā startēšana” ir {1}.", "It did not work (administrator permission not given?).`n`n“Fast startup” is now {1}."]
    return t
}

; ======================= settings (same file format as the C# build) =======================
class Cfg {
    static Transparency := 30, X := -2147483648, Y := -2147483648, TopMost := false
    static OffUntilUtc := 0, OffSlot := 0, LastUpdateCheck := 0, TrayPromoted := 0
    static OffBoot := 0            ; boot stamp (UTC yyyyMMddHHmm) of the Windows session in which the lock was switched off
    static RelockAfterBoot := 1    ; after a restart the lock always comes back on
    static LidTaskAsked := 0       ; version of the lid task we already offered at start (asked once per version)
    static Lang := ""              ; interface language ru / lv / en ("" = not chosen yet: the language of Windows)
    static Slots := [DEFAULT_SLOTS[1], DEFAULT_SLOTS[2], DEFAULT_SLOTS[3]]

    static Load() {
        try {
            if !FileExist(SETTINGS_FILE)
                return
            Loop Parse FileRead(SETTINGS_FILE), "`n", "`r" {
                p := InStr(A_LoopField, "=")
                if !p
                    continue
                k := Trim(SubStr(A_LoopField, 1, p - 1)), v := Trim(SubStr(A_LoopField, p + 1))
                if (k = "Lang") {
                    this.Lang := v
                    continue
                }
                if !IsInteger(v)
                    continue
                switch k {
                    case "Transparency": this.Transparency := Max(0, Min(MAX_TR, Integer(v)))
                    case "X": this.X := Integer(v)
                    case "Y": this.Y := Integer(v)
                    case "TopMost": this.TopMost := (v = "1")
                    case "OffUntilUtc": this.OffUntilUtc := Integer(v)
                    case "OffSlot": this.OffSlot := Integer(v)
                    case "LastUpdateCheck": this.LastUpdateCheck := Integer(v)
                    case "TrayPromoted": this.TrayPromoted := Integer(v)
                    case "OffBoot": this.OffBoot := Integer(v)
                    case "RelockAfterBoot": this.RelockAfterBoot := Integer(v)
                    case "LidTaskAsked": this.LidTaskAsked := Integer(v)
                    case "Slot1", "Slot2", "Slot3":
                        n := Integer(v)
                        if (n >= 1 && n <= MAX_SLOT_MIN)
                            this.Slots[Integer(SubStr(k, 5))] := n
                }
            }
            if (this.Lang = "")      ; installed before 3.8 (no language saved): it was Russian, keep it; new installs take the language of Windows
                this.Lang := "ru"
        }
    }

    static Save() {
        try {
            DirCreate(SETTINGS_DIR)
            f := FileOpen(SETTINGS_FILE, "w", "UTF-8-RAW")
            f.Write("Transparency=" this.Transparency "`r`nX=" this.X "`r`nY=" this.Y "`r`nTopMost=" (this.TopMost ? "1" : "0")
                . "`r`nOffUntilUtc=" this.OffUntilUtc "`r`nOffSlot=" this.OffSlot
                . "`r`nSlot1=" this.Slots[1] "`r`nSlot2=" this.Slots[2] "`r`nSlot3=" this.Slots[3]
                . "`r`nLastUpdateCheck=" this.LastUpdateCheck "`r`nTrayPromoted=" this.TrayPromoted
                . "`r`nOffBoot=" this.OffBoot "`r`nRelockAfterBoot=" this.RelockAfterBoot
                . "`r`nLidTaskAsked=" this.LidTaskAsked "`r`nLang=" this.Lang "`r`n")
            f.Close()
        }
    }
}

; ======================= the old separate "Календарь недель" widget =======================
; The calendar now lives in this widget. Removes the old one (window, logon task, Run key, uninstall entry, files)
; and returns its last position [x, y] (or "" when it was not there).
RetireOldCalendar() {
    pos := "", found := false
    cfgFile := A_AppData "\WeekCalendar\settings.ini"
    if FileExist(cfgFile) {
        x := "", y := ""
        try {
            Loop Parse FileRead(cfgFile), "`n", "`r" {
                if RegExMatch(A_LoopField, "^X=(-?\d+)$", &m)
                    x := Integer(m[1])
                else if RegExMatch(A_LoopField, "^Y=(-?\d+)$", &m)
                    y := Integer(m[1])
            }
        }
        if (x != "" && y != "" && x != -2147483648)
            pos := [x, y]
    }
    for h in WinGetList(OLD_CAL_TITLE " ahk_class AutoHotkeyGUI") {
        try {
            pid := WinGetPID(h)
            ProcessClose(pid)
            ProcessWaitClose(pid, 5)
            found := true
        }
    }
    try {
        TaskFolder().DeleteTask(OLD_CAL_TASK, 0)
        found := true
    }
    if (RegRead(RUN_KEY, "WeekCalendar", "") != "") {
        try RegDelete(RUN_KEY, "WeekCalendar")
        found := true
    }
    if (RegRead(OLD_CAL_UNINST, "DisplayName", "") != "") {
        try RegDeleteKey(OLD_CAL_UNINST)
        found := true
    }
    calDir := EnvGet("LOCALAPPDATA") "\Programs\WeekCalendar"
    if DirExist(calDir) {
        try DirDelete(calDir, true)
        found := true
    }
    if DirExist(A_AppData "\WeekCalendar")
        try DirDelete(A_AppData "\WeekCalendar", true)
    if found
        Log("старый виджет «Календарь недель» убран: календарь теперь встроен")
    return pos
}

; ======================= dates (calendar) =======================
CalToday() => FormatTime(A_Now, "yyyyMMdd")
DowMon0(d) => Mod(Integer(FormatTime(d, "WDay")) + 5, 7)       ; Monday = 0
AddDays(d, n) => FormatTime(DateAdd(d, n, "Days"), "yyyyMMdd")
IsoWeek(d) {
    th := AddDays(d, 3 - DowMon0(d))
    return (Integer(FormatTime(th, "YDay")) - 1) // 7 + 1
}

; month title, weekday heads and the date line under the calendar in the chosen language
CalMonth(m) {
    static lv := ["Janvāris", "Februāris", "Marts", "Aprīlis", "Maijs", "Jūnijs", "Jūlijs", "Augusts", "Septembris", "Oktobris", "Novembris", "Decembris"]
    static en := ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    return LANG = "lv" ? lv[m] : LANG = "en" ? en[m] : MONTHS[m]
}

CalDow(i) {
    static lv := ["Pr", "Ot", "Tr", "Ce", "Pk", "Se", "Sv"], en := ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
    return LANG = "lv" ? lv[i] : LANG = "en" ? en[i] : DOW[i]
}

; "Пятница, 11 декабря" / "Piektdiena, 11. decembris" / "Friday, 11 December"
CalFooter(d) {
    static lv := ["pirmdiena", "otrdiena", "trešdiena", "ceturtdiena", "piektdiena", "sestdiena", "svētdiena"]
    static en := ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    w := DowMon0(d) + 1, day := Integer(SubStr(d, 7, 2)), m := Integer(SubStr(d, 5, 2))
    if (LANG = "lv")
        s := lv[w] ", " day ". " StrLower(CalMonth(m))
    else if (LANG = "en")
        s := en[w] ", " day " " CalMonth(m)
    else
        s := DOW_LONG[w] ", " day " " MONTHS_GEN[m]
    return StrUpper(SubStr(s, 1, 1)) SubStr(s, 2)
}

; ======================= time helpers (.NET ticks, UTC) =======================
UtcTicksNow() => DateDiff(A_NowUTC, "16010101000000", "Seconds") * 10000000 + TICKS_1601
UtcOffsetSec() => Round(DateDiff(A_Now, A_NowUTC, "Seconds") / 60) * 60
TicksToLocal(t) => DateAdd(DateAdd("16010101000000", (t - TICKS_1601) // 10000000, "Seconds"), UtcOffsetSec(), "Seconds")

Left2(sec) {
    if (sec < 0)
        sec := 0
    mins := Ceil(sec / 60)
    return (mins // 60) ":" Format("{:02}", Mod(mins, 60))
}

; ---------- timer-button durations ----------
SlotLabel(m) {          ; short text on the button
    if (m < 60)
        return Tr("{1} мин", m)
    if (Mod(m, 60) = 0)
        return Tr("{1} ч", m // 60)
    return Tr("{1} ч", (m // 60) ":" Format("{:02}", Mod(m, 60)))
}

SlotLong(m) {           ; text for menus and the input box
    h := m // 60, mm := Mod(m, 60), s := ""
    if h
        s := Tr("{1} ч", h)
    if mm
        s .= (s ? " " : "") Tr("{1} мин", mm)
    return s
}

; C# Math.Round (banker's rounding), so sizes match the exe pixel for pixel.
RoundEven(x) {
    f := Floor(x), d := x - f
    if (d > 0.5)
        return f + 1
    if (d < 0.5)
        return f
    return Mod(f, 2) = 0 ? f : f + 1
}

; ======================= GDI+ helpers =======================
ARGB(a, r, g, b) => ((Integer(a) & 0xFF) << 24) | (Integer(r) << 16) | (Integer(g) << 8) | Integer(b)
ARGBc(a, c) => ARGB(a, c[1], c[2], c[3])

class Gp {
    static Start() {
        DllCall("LoadLibrary", "Str", "gdiplus", "Ptr")
        si := Buffer(24, 0), NumPut("UInt", 1, si, 0)
        tok := 0
        DllCall("gdiplus\GdiplusStartup", "UPtr*", &tok, "Ptr", si, "Ptr", 0)
    }
    static Rounded(x, y, w, h, r) {
        p := 0, d := r * 2
        DllCall("gdiplus\GdipCreatePath", "Int", 0, "Ptr*", &p)
        DllCall("gdiplus\GdipAddPathArc", "Ptr", p, "Float", x, "Float", y, "Float", d, "Float", d, "Float", 180, "Float", 90)
        DllCall("gdiplus\GdipAddPathArc", "Ptr", p, "Float", x + w - d, "Float", y, "Float", d, "Float", d, "Float", 270, "Float", 90)
        DllCall("gdiplus\GdipAddPathArc", "Ptr", p, "Float", x + w - d, "Float", y + h - d, "Float", d, "Float", d, "Float", 0, "Float", 90)
        DllCall("gdiplus\GdipAddPathArc", "Ptr", p, "Float", x, "Float", y + h - d, "Float", d, "Float", d, "Float", 90, "Float", 90)
        DllCall("gdiplus\GdipClosePathFigure", "Ptr", p)
        return p
    }
    static Brush(argb) {
        b := 0
        DllCall("gdiplus\GdipCreateSolidFill", "UInt", argb, "Ptr*", &b)
        return b
    }
    static Pen(argb, w, round := false) {
        p := 0
        DllCall("gdiplus\GdipCreatePen1", "UInt", argb, "Float", w, "Int", 0, "Ptr*", &p)
        if round {
            DllCall("gdiplus\GdipSetPenStartCap", "Ptr", p, "Int", 2)
            DllCall("gdiplus\GdipSetPenEndCap", "Ptr", p, "Int", 2)
        }
        return p
    }
    static FillRounded(g, argb, x, y, w, h, r) {
        p := this.Rounded(x, y, w, h, r), b := this.Brush(argb)
        DllCall("gdiplus\GdipFillPath", "Ptr", g, "Ptr", b, "Ptr", p)
        DllCall("gdiplus\GdipDeleteBrush", "Ptr", b), DllCall("gdiplus\GdipDeletePath", "Ptr", p)
    }
    static DrawRounded(g, argb, width, x, y, w, h, r) {
        p := this.Rounded(x, y, w, h, r), pn := this.Pen(argb, width)
        DllCall("gdiplus\GdipDrawPath", "Ptr", g, "Ptr", pn, "Ptr", p)
        DllCall("gdiplus\GdipDeletePen", "Ptr", pn), DllCall("gdiplus\GdipDeletePath", "Ptr", p)
    }
    static Line(g, pen, x1, y1, x2, y2) => DllCall("gdiplus\GdipDrawLine", "Ptr", g, "Ptr", pen, "Float", x1, "Float", y1, "Float", x2, "Float", y2)
    static Arc(g, pen, x, y, w, h, s, sw) => DllCall("gdiplus\GdipDrawArc", "Ptr", g, "Ptr", pen, "Float", x, "Float", y, "Float", w, "Float", h, "Float", s, "Float", sw)
    static FillEllipse(g, argb, x, y, w, h) {
        b := this.Brush(argb)
        DllCall("gdiplus\GdipFillEllipse", "Ptr", g, "Ptr", b, "Float", x, "Float", y, "Float", w, "Float", h)
        DllCall("gdiplus\GdipDeleteBrush", "Ptr", b)
    }
    static Lines(g, pen, pts) {
        buf := Buffer(pts.Length * 4)
        for i, v in pts
            NumPut("Float", v, buf, (i - 1) * 4)
        DllCall("gdiplus\GdipDrawLines", "Ptr", g, "Ptr", pen, "Ptr", buf, "Int", pts.Length // 2)
    }
    static Font(name, px) {
        fam := 0, f := 0
        if DllCall("gdiplus\GdipCreateFontFamilyFromName", "WStr", name, "Ptr", 0, "Ptr*", &fam) != 0 {
            DllCall("gdiplus\GdipCreateFontFamilyFromName", "WStr", "Segoe UI", "Ptr", 0, "Ptr*", &fam)
            style := InStr(name, "Semibold") ? 1 : 0
        } else
            style := 0
        DllCall("gdiplus\GdipCreateFont", "Ptr", fam, "Float", px, "Int", style, "Int", 2, "Ptr*", &f)
        return f
    }
    static Text(g, s, font, color, x, y, w, h, align, shadow) {
        fmt := 0
        DllCall("gdiplus\GdipCreateStringFormat", "Int", 0x1000, "UShort", 0, "Ptr*", &fmt)   ; NoWrap
        DllCall("gdiplus\GdipSetStringFormatAlign", "Ptr", fmt, "Int", align)
        DllCall("gdiplus\GdipSetStringFormatLineAlign", "Ptr", fmt, "Int", 1)
        DllCall("gdiplus\GdipSetStringFormatTrimming", "Ptr", fmt, "Int", 3)            ; EllipsisCharacter
        rc := Buffer(16)
        sb := this.Brush(ARGB(110, 0, 0, 0))
        NumPut("Float", x + shadow, "Float", y + shadow, "Float", w, "Float", h, rc)
        DllCall("gdiplus\GdipDrawString", "Ptr", g, "WStr", s, "Int", -1, "Ptr", font, "Ptr", rc, "Ptr", fmt, "Ptr", sb)
        b := this.Brush(color)
        NumPut("Float", x, "Float", y, "Float", w, "Float", h, rc)
        DllCall("gdiplus\GdipDrawString", "Ptr", g, "WStr", s, "Int", -1, "Ptr", font, "Ptr", rc, "Ptr", fmt, "Ptr", b)
        DllCall("gdiplus\GdipDeleteBrush", "Ptr", sb), DllCall("gdiplus\GdipDeleteBrush", "Ptr", b)
        DllCall("gdiplus\GdipDeleteStringFormat", "Ptr", fmt)
    }
}

; ======================= laptop lid: what Windows does when the lid is closed =======================
; The setting of the active power plan (both on mains and on battery). No admin rights needed.
; Values: 0 nothing, 1 sleep, 2 hibernate, 3 shut down.
LidGuid(s) {
    g := Buffer(16, 0)
    DllCall("ole32\CLSIDFromString", "Str", s, "Ptr", g)
    return g
}

PowerOnBattery() {
    sps := Buffer(12, 0)    ; SYSTEM_POWER_STATUS: 1st byte ACLineStatus (0 = battery)
    DllCall("GetSystemPowerStatus", "Ptr", sps)
    return NumGet(sps, 0, "UChar") = 0
}

LidPresent() {
    caps := Buffer(128, 0)    ; SYSTEM_POWER_CAPABILITIES: 3rd byte = LidPresent
    if (DllCall("powrprof\CallNtPowerInformation", "Int", 4, "Ptr", 0, "UInt", 0, "Ptr", caps, "UInt", caps.Size, "UInt") != 0)
        return false
    return NumGet(caps, 2, "UChar") != 0
}

HibernateAllowed() => DllCall("powrprof\IsPwrHibernateAllowed", "UChar") != 0

; "Fast startup" turns a shut-down into a half-hibernation. It only works when hibernation is enabled.
; A group policy (Policies\...\System\HiberbootEnabled) overrides the normal setting. Missing value = Windows default (on).
FastStartupPolicy() => RegRead("HKLM\SOFTWARE\Policies\Microsoft\Windows\System", "HiberbootEnabled", "")
FastStartupSetting() {
    pol := FastStartupPolicy()
    if (pol != "")
        return Integer(pol) = 1
    return RegRead("HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Power", "HiberbootEnabled", 1) = 1
}
FastStartupActive() => FastStartupSetting() && HibernateAllowed()

LidRead(&ac, &dc) {
    ac := -1, dc := -1, p := 0
    if (DllCall("powrprof\PowerGetActiveScheme", "Ptr", 0, "Ptr*", &p, "UInt") != 0)
        return
    sub := LidGuid("{4f971e89-eebd-4455-a8de-9e59040e7347}"), st := LidGuid("{5ca83367-6e45-459f-a27b-476b1d01c936}")
    v := 0
    if (DllCall("powrprof\PowerReadACValueIndex", "Ptr", 0, "Ptr", p, "Ptr", sub, "Ptr", st, "UInt*", &v, "UInt") = 0)
        ac := v
    v := 0
    if (DllCall("powrprof\PowerReadDCValueIndex", "Ptr", 0, "Ptr", p, "Ptr", sub, "Ptr", st, "UInt*", &v, "UInt") = 0)
        dc := v
    DllCall("LocalFree", "Ptr", p)
}

; Writes the action for mains and battery, applies the plan, reads it back: true only when Windows really has it.
LidWrite(action) {
    p := 0
    if (DllCall("powrprof\PowerGetActiveScheme", "Ptr", 0, "Ptr*", &p, "UInt") != 0)
        return false
    sub := LidGuid("{4f971e89-eebd-4455-a8de-9e59040e7347}"), st := LidGuid("{5ca83367-6e45-459f-a27b-476b1d01c936}")
    DllCall("powrprof\PowerWriteACValueIndex", "Ptr", 0, "Ptr", p, "Ptr", sub, "Ptr", st, "UInt", action, "UInt")
    DllCall("powrprof\PowerWriteDCValueIndex", "Ptr", 0, "Ptr", p, "Ptr", sub, "Ptr", st, "UInt", action, "UInt")
    DllCall("powrprof\PowerSetActiveScheme", "Ptr", 0, "Ptr", p, "UInt")
    DllCall("LocalFree", "Ptr", p)
    LidRead(&ac, &dc)
    return ac = action && dc = action
}

; Group policy that pins the lid action (HKLM, overrides the power plan for mains and battery).
global LID_POLICY_KEY := "HKLM\SOFTWARE\Policies\Microsoft\Power\PowerSettings\5ca83367-6e45-459f-a27b-476b1d01c936"
LidPolicyExists() {
    try {
        RegRead(LID_POLICY_KEY, "ACSettingIndex")
        return true
    }
    try {
        RegRead(LID_POLICY_KEY, "DCSettingIndex")
        return true
    }
    return false
}

ActiveSchemeGuid() {
    p := 0, s := ""
    if (DllCall("powrprof\PowerGetActiveScheme", "Ptr", 0, "Ptr*", &p, "UInt") = 0) {
        gs := Buffer(80, 0)
        DllCall("ole32\StringFromGUID2", "Ptr", p, "Ptr", gs, "Int", 40)
        s := Trim(StrGet(gs), "{}")
        DllCall("LocalFree", "Ptr", p)
    }
    return StrLower(s)
}

LidName(a) => a = 0 ? "Ничего не делать" : a = 1 ? "Сон" : a = 2 ? "Гибернация" : a = 3 ? "Выключить" : "?"

; ---- lid action pinned by a group policy: write it straight into the power plan (3.4, fixed in 3.9) ----
; Where the active power plan keeps the lid action in the registry.
LidPlanKey() => "HKLM\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes\" ActiveSchemeGuid()
    . "\4f971e89-eebd-4455-a8de-9e59040e7347\5ca83367-6e45-459f-a27b-476b1d01c936"

; What the registry holds (-1 = no value). Any user may read it.
LidRegRead(&ac, &dc) {
    ac := -1, dc := -1
    try ac := Integer(RegRead(LidPlanKey(), "ACSettingIndex"))
    try dc := Integer(RegRead(LidPlanKey(), "DCSettingIndex"))
}

; With admin rights (Windows asks): removes the policy key and writes the action into the power plan in the registry.
; On some laptops only SYSTEM may write that key - even an administrator is refused (ThinkPad P14s, 11.12.2026: the
; widget then said "Windows не приняла настройку"). So when the admin write does not stick, a one-time task that runs
; as SYSTEM writes it and is removed again. What happened goes to the log.
LidDirectWrite(a, pol) {
    planKey := LidPlanKey()
    tmp := A_Temp "\LockToggle-lidwrite"
    regCmd := 'reg add "' planKey '" /v ACSettingIndex /t REG_DWORD /d ' a ' /f & reg add "' planKey '" /v DCSettingIndex /t REG_DWORD /d ' a ' /f'
    xml := StrReplace(StrReplace(LidWriteXml(), "{CMD}", XmlEsc(A_ComSpec)), "{ARGS}", XmlEsc("/c " regCmd))
    ps := StrReplace(StrReplace(StrReplace(LidWriteInstaller(), "{POL}", pol ? LID_POLICY_KEY : ""), "{KEY}", planKey), "{A}", a)
    try DirDelete(tmp, true)
    try {
        DirCreate(tmp)
        WriteUtf8Bom(tmp "\lid-write.xml", xml)
        WriteUtf8Bom(tmp "\lid-write.ps1", ps)
    } catch as e {
        Log("крышка: не смог подготовить файлы прямой записи: " e.Message)
        return
    }
    try RunWait('*RunAs "' EnvGet("SystemRoot") '\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' tmp '\lid-write.ps1"', , "Hide")
    catch
        Log("крышка: разрешение администратора не дали")
    resTxt := ""
    try resTxt := Trim(FileRead(tmp "\result.txt", "UTF-8"), " `t`r`n")
    try DirDelete(tmp, true)
    if (resTxt != "")
        Log("крышка: прямая запись — " StrReplace(resTxt, "`r`n", "; "))
}

; One-time task, runs as SYSTEM: writes the lid action into the power plan key.
LidWriteXml() {
    return "
    (
    <Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
      <RegistrationInfo>
        <Description>windows-widgets: one-time write of the lid action into the power plan (removed right after)</Description>
      </RegistrationInfo>
      <Principals>
        <Principal id="Author">
          <UserId>S-1-5-18</UserId>
          <RunLevel>HighestAvailable</RunLevel>
        </Principal>
      </Principals>
      <Settings>
        <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
        <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
        <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
        <AllowStartOnDemand>true</AllowStartOnDemand>
        <Enabled>true</Enabled>
        <ExecutionTimeLimit>PT1M</ExecutionTimeLimit>
      </Settings>
      <Actions Context="Author">
        <Exec>
          <Command>{CMD}</Command>
          <Arguments>{ARGS}</Arguments>
        </Exec>
      </Actions>
    </Task>
    )"
}

; Runs elevated. Each step is checked by reading the registry back; the outcome goes to result.txt.
LidWriteInstaller() {
    return "
    (
    $res = Join-Path $PSScriptRoot 'result.txt'
    $out = @()
    $pol = '{POL}'
    $key = '{KEY}'
    $a = {A}
    function Have {
        try {
            $p = Get-ItemProperty -Path ('Registry::' + $key) -ErrorAction Stop
            return ($p.ACSettingIndex -eq $a -and $p.DCSettingIndex -eq $a)
        } catch { return $false }
    }
    try {
        if ($pol -ne '') {
            & reg.exe delete $pol /f 2>&1 | Out-Null
            $out += $(if (Test-Path ('Registry::' + $pol)) { 'политика осталась' } else { 'политика снята' })
        }
        & reg.exe add $key /v ACSettingIndex /t REG_DWORD /d $a /f 2>&1 | Out-Null
        & reg.exe add $key /v DCSettingIndex /t REG_DWORD /d $a /f 2>&1 | Out-Null
        if (Have) {
            $out += 'запись администратором прошла'
        } else {
            $out += 'администратору запись запрещена, пишу от имени системы'
            $name = 'WindowsWidgets LidWrite'
            $xml = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'lid-write.xml'))
            $svc = New-Object -ComObject Schedule.Service
            $svc.Connect()
            $folder = $svc.GetFolder('\')
            $task = $folder.RegisterTask($name, $xml, 6, 'SYSTEM', $null, 5)
            $null = $task.Run($null)
            for ($i = 0; $i -lt 40 -and -not (Have); $i++) { Start-Sleep -Milliseconds 250 }
            try { $folder.DeleteTask($name, 0) } catch { $out += 'разовую задачу не удалил: ' + $_.Exception.Message }
            $out += $(if (Have) { 'запись от имени системы прошла' } else { 'запись от имени системы НЕ прошла' })
        }
        & powercfg.exe /setactive scheme_current 2>&1 | Out-Null
    } catch {
        $out += 'ошибка: ' + $_.Exception.Message
    }
    $out | Set-Content -Path $res -Encoding UTF8
    )"
}

; ---- lid "Выключить полностью" must shut down always (3.5) ----
; Windows carries out the lid action only while the screen is on. When the screen has already gone off by itself
; (idle timeout on battery, 30 s on the lock screen, right after unplugging), closing the lid leaves the laptop in
; Modern Standby (S0) - for hours, with everything in memory (seen on two laptops, Oct-Dec 2026). Two guards:
; 1) a system task (runs as SYSTEM, installed once - Windows asks for admin rights): when Windows enters standby with
;    the lid closed and the lid action is "shut down", it shuts the laptop down. It reads the lid action itself,
;    so "Сон" / "Ничего не делать" chosen in the widget keep working.
; 2) the widget itself: it hears the lid close; if the action is "shut down" and Windows has not shut down
;    LID_GRACE_MS later while awake, it shuts down (no admin rights needed).
global LIDTASK_NAME := "WindowsWidgets LidShutdown", LIDTASK_VER := 1
global LIDTASK_SCRIPT := EnvGet("ProgramFiles") "\WindowsWidgets\lid-shutdown.ps1"
global LIDTASK_LOG := EnvGet("ProgramData") "\WindowsWidgets\lid-shutdown.log"
global LID_GRACE_MS := 6000

; The task is in place: its script (current version) and the task itself. The task is readable by every user;
; "access denied" (an older or hand-made install) also means it is there.
LidTaskOk() {
    try {
        if !(RegExMatch(FileRead(LIDTASK_SCRIPT, "UTF-8"), "m)^\s*# windows-widgets lid-shutdown v(\d+)", &m) && Integer(m[1]) >= LIDTASK_VER)
            return false
    } catch
        return false
    try {
        TaskFolder().GetTask(LIDTASK_NAME)
        return true
    } catch as e
        return InStr(e.Message, "80070005") > 0
}

WriteUtf8Bom(path, txt) {        ; Windows PowerShell 5.1 reads Russian text right only with the BOM
    f := FileOpen(path, "w", "UTF-8")
    f.Write(txt)
    f.Close()
}

; Installs (or updates) the task; Windows asks for admin rights. True when it is in place afterwards.
LidTaskInstall() {
    tmp := A_Temp "\LockToggle-lidtask"
    try DirDelete(tmp, true)
    try {
        DirCreate(tmp)
        WriteUtf8Bom(tmp "\lid-shutdown.ps1", LidTaskScript())
        WriteUtf8Bom(tmp "\lid-task.xml", LidTaskXml())
        WriteUtf8Bom(tmp "\install.ps1", LidTaskInstaller())
    } catch as e {
        Log("задача крышки: не смог подготовить файлы: " e.Message)
        return false
    }
    Log("задача крышки: ставлю, Windows спрашивает разрешение администратора")
    try RunWait('*RunAs "' EnvGet("SystemRoot") '\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' tmp '\install.ps1"', , "Hide")
    catch
        Log("задача крышки: разрешение администратора не дали")
    r := ""
    try r := Trim(FileRead(tmp "\result.txt", "UTF-8"), " `t`r`n")
    try DirDelete(tmp, true)
    ok := LidTaskOk()
    Log("задача крышки: " (ok ? "поставлена" : "НЕ поставлена") (r != "" && r != "ok" ? " (" r ")" : ""))
    return ok
}

; Asks and installs. reason goes to the log.
; ask = false: the user has just chosen "Выключить полностью" in the menu - no question, Windows asks for admin rights itself.
LidTaskOffer(reason, ask := true) {
    if LidTaskOk()
        return true
    r := ask ? MsgBox(Tr("@lidtask_ask"), Tr(APP_TITLE), "YesNo Icon?") : "Yes"
    if (r != "Yes") {
        Log("задача крышки: «Нет» (" reason ")")
        return false
    }
    ok := LidTaskInstall()
    if ok
        TrayTip(Tr("@lidtask_ok"), Tr(APP_TITLE), "Iconi")
    else
        TrayTip(Tr("@lidtask_fail"), Tr(APP_TITLE), "Icon!")
    return ok
}

; The script the task runs (as SYSTEM). The first line is the version the widget checks.
LidTaskScript() {
    return "
    (
    # windows-widgets lid-shutdown v1
    # Started by the task 'WindowsWidgets LidShutdown' (SYSTEM) when Windows enters standby with the lid closed.
    # Windows runs the lid action only while the screen is on; when the screen had already gone off by itself,
    # a closed lid leaves the laptop in standby. If the lid action is 'shut down' (3; widget: Выключить полностью),
    # shut down fully. Any other lid action: do nothing. Installed by the widget from github.com/777rigaoffice777-hash/windows-widgets
    param([switch]$DryRun)
    $logDir = Join-Path $env:ProgramData 'WindowsWidgets'
    $log = Join-Path $logDir 'lid-shutdown.log'
    function Write-Log($m) {
        try {
            New-Item -ItemType Directory -Force $logDir | Out-Null
            Add-Content -Path $log -Value ('{0:yyyy-MM-dd HH:mm:ss} {1}' -f (Get-Date), $m) -Encoding UTF8
        } catch {}
    }
    $sub = '4f971e89-eebd-4455-a8de-9e59040e7347'
    $lid = '5ca83367-6e45-459f-a27b-476b1d01c936'
    # power source: true = mains, false = battery, null = unknown
    $onAC = $null
    try { $onAC = [bool](Get-CimInstance -Namespace root\wmi -ClassName BatteryStatus -ErrorAction Stop | Select-Object -First 1).PowerOnline } catch {}
    # lid action: a group policy wins over the power plan; otherwise the active plan (the widget writes it there)
    $ac = $null; $dc = $null
    $pol = 'HKLM:\SOFTWARE\Policies\Microsoft\Power\PowerSettings\' + $lid
    if (Test-Path $pol) { $p = Get-ItemProperty $pol; $ac = $p.ACSettingIndex; $dc = $p.DCSettingIndex }
    if ($null -eq $ac -or $null -eq $dc) {
        $q = powercfg /qh scheme_current $sub $lid | Out-String
        $v = @([regex]::Matches($q, ':\s*0x([0-9a-fA-F]+)') | ForEach-Object { [Convert]::ToInt32($_.Groups[1].Value, 16) })
        if ($v.Count -ge 2) {
            if ($null -eq $ac) { $ac = $v[0] }
            if ($null -eq $dc) { $dc = $v[1] }
        }
    }
    if ($onAC -eq $true) { $act = $ac; $src = 'сеть' }
    elseif ($onAC -eq $false) { $act = $dc; $src = 'батарея' }
    else { $act = $(if ($ac -eq 3 -or $dc -eq 3) { 3 } else { $ac }); $src = 'питание не определено' }
    $names = @{ 0 = 'Ничего не делать'; 1 = 'Сон'; 2 = 'Гибернация'; 3 = 'Выключить' }
    $name = if ($null -ne $act -and $names.ContainsKey([int]$act)) { $names[[int]$act] } else { 'неизвестно: ' + $act }
    if ($act -ne 3) {
        Write-Log ('крышка закрыта, ждущий режим; действие крышки ' + $name + ' (' + $src + ') - не выключаю')
        exit 0
    }
    if ($DryRun) {
        Write-Log ('ПРОВЕРКА: действие крышки ' + $name + ' (' + $src + ') - ноутбук был бы выключен')
        exit 0
    }
    Write-Log ('крышка закрыта, ждущий режим; действие ' + $name + ' (' + $src + ') - выключаю полностью')
    & (Join-Path $env:SystemRoot 'System32\shutdown.exe') /s /f /t 0
    if ($LASTEXITCODE -ne 0) {
        Write-Log ('shutdown.exe вернул ' + $LASTEXITCODE + ' - выключаю через Stop-Computer')
        Stop-Computer -Force
    }
    )"
}

; Trigger: Kernel-Power 506 "entering Modern Standby" with the lid closed, for any reason.
LidTaskXml() {
    return "
    (
    <Task version="1.4" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
      <RegistrationInfo>
        <Description>windows-widgets: the lid is closed while the screen is already off - Windows leaves the laptop in standby. If the lid action is Shut down (widget: Выключить полностью), shut down fully.</Description>
      </RegistrationInfo>
      <Triggers>
        <EventTrigger>
          <Enabled>true</Enabled>
          <Subscription>&lt;QueryList&gt;&lt;Query Id="0" Path="System"&gt;&lt;Select Path="System"&gt;*[System[Provider[@Name='Microsoft-Windows-Kernel-Power'] and EventID=506] and EventData[Data[@Name='LidOpenState']='false']]&lt;/Select&gt;&lt;/Query&gt;&lt;/QueryList&gt;</Subscription>
        </EventTrigger>
      </Triggers>
      <Principals>
        <Principal id="Author">
          <UserId>S-1-5-18</UserId>
          <RunLevel>HighestAvailable</RunLevel>
        </Principal>
      </Principals>
      <Settings>
        <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
        <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
        <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
        <AllowHardTerminate>true</AllowHardTerminate>
        <StartWhenAvailable>true</StartWhenAvailable>
        <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
        <IdleSettings>
          <StopOnIdleEnd>false</StopOnIdleEnd>
          <RestartOnIdle>false</RestartOnIdle>
        </IdleSettings>
        <AllowStartOnDemand>true</AllowStartOnDemand>
        <Enabled>true</Enabled>
        <Hidden>false</Hidden>
        <RunOnlyIfIdle>false</RunOnlyIfIdle>
        <WakeToRun>false</WakeToRun>
        <ExecutionTimeLimit>PT5M</ExecutionTimeLimit>
        <Priority>4</Priority>
      </Settings>
      <Actions Context="Author">
        <Exec>
          <Command>{PS}</Command>
          <Arguments>-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{SCRIPT}"</Arguments>
        </Exec>
      </Actions>
    </Task>
    )"
}

; Runs elevated: puts the script into Program Files (only admins can change it there) and registers the task.
LidTaskInstaller() {
    return "
    (
    $ErrorActionPreference = 'Stop'
    $res = Join-Path $PSScriptRoot 'result.txt'
    try {
        $dir = Join-Path $env:ProgramFiles 'WindowsWidgets'
        $dst = Join-Path $dir 'lid-shutdown.ps1'
        New-Item -ItemType Directory -Force $dir | Out-Null
        Copy-Item (Join-Path $PSScriptRoot 'lid-shutdown.ps1') $dst -Force
        $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $xml = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'lid-task.xml')).Replace('{PS}', $ps).Replace('{SCRIPT}', $dst)
        $svc = New-Object -ComObject Schedule.Service
        $svc.Connect()
        # runs as SYSTEM; every user may read it (the widget checks that it is there)
        $null = $svc.GetFolder('\').RegisterTask('WindowsWidgets LidShutdown', $xml, 6, 'SYSTEM', $null, 5, 'D:(A;;FA;;;BA)(A;;FA;;;SY)(A;;FR;;;AU)')
        'ok' | Set-Content -Path $res -Encoding UTF8
    } catch {
        ('ошибка: ' + $_.Exception.Message) | Set-Content -Path $res -Encoding UTF8
    }
    )"
}
; ======================= sound devices and Bluetooth (3.12, Jan 22.12.2026) =======================
; The folding block "Звук и Bluetooth": default playback device, default microphone, Bluetooth radio and paired devices.
; Everything is read from Windows itself (Core Audio, Windows.Devices.Radios, Bluetooth API); no admin rights needed.
SndPKey(fmtid, pid) {
    k := Buffer(20, 0)
    DllCall("ole32\CLSIDFromString", "Str", fmtid, "Ptr", k)
    NumPut("UInt", pid, k, 16)
    return k
}

SndEnum() => ComObject("{BCDE0395-E52F-467C-8E3D-C4579291692E}", "{A95664D2-9614-4F35-A746-DE8DB63617E6}")   ; IMMDeviceEnumerator

SndDevId(dev) {
    ComCall(5, dev, "Ptr*", &p := 0)                    ; IMMDevice::GetId
    id := StrGet(p, "UTF-16")
    DllCall("ole32\CoTaskMemFree", "Ptr", p)
    return id
}

; A property of an audio endpoint: text, or a GUID as text.
SndDevProp(dev, key) {
    v := ""
    try {
        ComCall(4, dev, "UInt", 0, "Ptr*", &ps := 0)    ; OpenPropertyStore(STGM_READ)
        pv := Buffer(24, 0)
        try {
            ComCall(5, ps, "Ptr", key, "Ptr", pv)       ; IPropertyStore::GetValue
            vt := NumGet(pv, 0, "UShort")
            if (vt = 31)                                ; VT_LPWSTR
                v := StrGet(NumGet(pv, 8, "Ptr"), "UTF-16")
            else if (vt = 72) {                         ; VT_CLSID
                gs := Buffer(80, 0)
                DllCall("ole32\StringFromGUID2", "Ptr", NumGet(pv, 8, "Ptr"), "Ptr", gs, "Int", 40)
                v := StrGet(gs)
            }
            DllCall("ole32\PropVariantClear", "Ptr", pv)
        }
        ObjRelease(ps)
    }
    return v
}

; The driver part (KS filter) the endpoint hangs on. For Bluetooth sound it is "…bthenum#…<address>…" or "…bthhfenum#…".
SndFilterId(dev) {
    f := ""
    try {
        ComCall(3, dev, "Ptr", LidGuid("{2A07407E-6497-4A18-9787-32F79BD0D98F}"), "UInt", 23, "Ptr", 0, "Ptr*", &topo := 0)   ; Activate(IDeviceTopology)
        try {
            ComCall(4, topo, "UInt", 0, "Ptr*", &conn := 0)         ; GetConnector(0)
            try {
                ComCall(10, conn, "Ptr*", &ps := 0)                 ; GetDeviceIdConnectedTo
                f := StrGet(ps, "UTF-16")
                DllCall("ole32\CoTaskMemFree", "Ptr", ps)
            }
            ObjRelease(conn)
        }
        ObjRelease(topo)
    }
    return f
}

SndDefaultId(flow, role := 0) {
    id := ""
    try {
        en := SndEnum()
        ComCall(4, en, "Int", flow, "Int", role, "Ptr*", &d := 0)   ; GetDefaultAudioEndpoint
        id := SndDevId(d)
        ObjRelease(d)
    }
    return id
}

; flow: 0 = playback, 1 = recording. mask: 1 = working devices, 9 = also the disconnected ones.
; deep: also the driver part and the container (what physical device the endpoint belongs to).
SndList(flow, mask := 1, deep := false) {
    static kName := SndPKey("{A45C254E-DF1C-4EFD-8020-67D146A850E0}", 14)     ; PKEY_Device_FriendlyName
    static kCont := SndPKey("{8C7ED206-3F8A-4827-B3AB-AE9E1FAEFC6C}", 2)      ; PKEY_Device_ContainerId
    list := []
    try {
        en := SndEnum()
        defId := SndDefaultId(flow)
        ComCall(3, en, "Int", flow, "UInt", mask, "Ptr*", &col := 0)          ; EnumAudioEndpoints
        ComCall(3, col, "UInt*", &n := 0)                                     ; GetCount
        Loop n {
            ComCall(4, col, "UInt", A_Index - 1, "Ptr*", &d := 0)             ; Item
            try {
                id := SndDevId(d)
                list.Push({id: id, name: SndDevProp(d, kName), def: id = defId
                    , filt: deep ? SndFilterId(d) : "", cont: deep ? SndDevProp(d, kCont) : ""})
            }
            ObjRelease(d)
        }
        ObjRelease(col)
    }
    return list
}

; Name of the default device ("" = there is none).
SndDefaultName(flow) {
    for d in SndList(flow)
        if d.def
            return d.name
    return ""
}

; Makes the device the default one for everything (sound, media, calls). True when Windows really has it now.
SndSetDefault(id) {
    try {
        pc := ComObject("{870AF99C-171D-4F9E-AF0D-E63DF40C2BC9}", "{F8679F50-850A-41CF-9C72-430F290290C8}")   ; IPolicyConfig
        Loop 3
            ComCall(13, pc, "WStr", id, "Int", A_Index - 1)       ; SetDefaultEndpoint(id, role)
    }
    return SndDefaultId(0) = id || SndDefaultId(1) = id
}

class Bt {
    static rad := 0      ; cached IRadio pointer (not "radio": that would clash with the method Radio)

    ; Waits (5 s at most) for a WinRT operation and returns its result (0 = not completed). Releases the operation.
    static Await(op) {
        res := 0
        try {
            info := ComObjQuery(op, "{00000036-0000-0000-C000-000000000046}")   ; IAsyncInfo
            t0 := A_TickCount
            Loop {
                ComCall(7, info, "Int*", &st := 0)      ; get_Status: 0 started, 1 completed
                if (st != 0 || A_TickCount - t0 > 5000)
                    break
                Sleep 10
            }
            if (st = 1)
                ComCall(8, op, "Ptr*", &res)            ; IAsyncOperation::GetResults
            info := ""
        }
        ObjRelease(op)
        return res
    }

    ; The Bluetooth radio of this PC (Windows.Devices.Radios.Radio), 0 = there is none.
    static Radio() {
        if this.rad
            return this.rad
        try {
            DllCall("combase\RoInitialize", "UInt", 0)
            cls := "Windows.Devices.Radios.Radio"
            DllCall("combase\WindowsCreateString", "WStr", cls, "UInt", StrLen(cls), "Ptr*", &hs := 0)
            hr := DllCall("combase\RoGetActivationFactory", "Ptr", hs, "Ptr", LidGuid("{5FB6A12E-67CB-46AE-AAE9-65919F86EFF4}"), "Ptr*", &fac := 0, "UInt")
            DllCall("combase\WindowsDeleteString", "Ptr", hs)
            if hr
                return 0
            ComCall(6, fac, "Ptr*", &op := 0)           ; IRadioStatics::GetRadiosAsync
            ObjRelease(fac)
            vec := this.Await(op)
            if !vec
                return 0
            ComCall(7, vec, "UInt*", &n := 0)           ; IVectorView::get_Size
            Loop n {
                ComCall(6, vec, "UInt", A_Index - 1, "Ptr*", &r := 0)   ; GetAt
                kind := 0
                try ComCall(11, r, "Int*", &kind)       ; IRadio::get_Kind: 3 = Bluetooth
                if (kind = 3 && !this.rad)
                    this.rad := r
                else
                    ObjRelease(r)
            }
            ObjRelease(vec)
        }
        return this.rad
    }

    ; -1 = no Bluetooth in this PC, 1 = on, 0 = off
    static State() {
        r := this.Radio()
        if !r
            return -1
        try {
            ComCall(9, r, "Int*", &st := 0)             ; get_State: 1 on, 2 off, 3 disabled
            return st = 1 ? 1 : 0
        } catch {
            ObjRelease(r)                               ; the adapter is gone (USB dongle pulled out): look again next time
            this.rad := 0
            return -1
        }
    }

    ; Switches Bluetooth on / off. True when Windows really has it now.
    static SetState(on) {
        r := this.Radio()
        if !r
            return false
        try {
            ComCall(6, r, "Int", on ? 1 : 2, "Ptr*", &op := 0)      ; SetStateAsync
            this.Await(op)
        }
        Loop 20 {                                       ; the radio needs a moment
            if (this.State() = (on ? 1 : 0))
                return true
            Sleep 100
        }
        return false
    }

    ; Paired devices: [{addr, name, connected, filts}]. filts = sound driver parts of the device (empty = not a sound device).
    static Devices() {
        list := [], eps := []
        for flow in [0, 1]
            for e in SndList(flow, 9, true)
                eps.Push(e)
        try {
            sp := Buffer(40, 0)             ; BLUETOOTH_DEVICE_SEARCH_PARAMS: paired + remembered + connected, no search in the air
            NumPut("UInt", 40, "Int", 1, "Int", 1, "Int", 0, "Int", 1, "Int", 0, sp)
            di := Buffer(560, 0)            ; BLUETOOTH_DEVICE_INFO
            NumPut("UInt", 560, di)
            h := DllCall("bthprops.cpl\BluetoothFindFirstDevice", "Ptr", sp, "Ptr", di, "Ptr")
            while h {
                addr := Format("{:012X}", NumGet(di, 8, "Int64"))
                name := StrGet(di.Ptr + 64, 248, "UTF-16")
                filts := Map(), conts := Map()
                for e in eps
                    if InStr(e.filt, addr) {            ; the driver part carries the address of the device
                        filts[e.filt] := 1
                        if (e.cont != "")
                            conts[e.cont] := 1
                    }
                for e in eps                            ; the hands-free part of the same device has no address in its name
                    if (e.cont != "" && conts.Has(e.cont) && InStr(e.filt, "bth"))
                        filts[e.filt] := 1
                fl := []
                for f in filts
                    fl.Push(f)
                list.Push({addr: addr, name: name != "" ? name : addr, connected: NumGet(di, 20, "Int") != 0, filts: fl})
                NumPut("UInt", 560, di)
                if !DllCall("bthprops.cpl\BluetoothFindNextDevice", "Ptr", h, "Ptr", di) {
                    DllCall("bthprops.cpl\BluetoothFindDeviceClose", "Ptr", h)
                    break
                }
            }
        }
        return list
    }

    ; Connects / disconnects the sound of a paired Bluetooth device (speaker, headphones): asks its audio driver,
    ; the same way the "Connect" button in Windows does. Returns how many driver parts took the request.
    static Connect(dev, on) {
        ok := 0
        try {
            en := SndEnum()
            prop := Buffer(24, 0)                       ; KSPROPERTY: KSPROPSETID_BtAudio, ONESHOT_RECONNECT (0) / ONESHOT_DISCONNECT (1), TYPE_GET
            DllCall("ole32\CLSIDFromString", "Str", "{7FA06C40-B8F6-4C7E-8556-E8C33A12E54D}", "Ptr", prop)
            NumPut("UInt", on ? 0 : 1, "UInt", 1, prop, 16)
            for f in dev.filts {
                try {
                    ComCall(5, en, "WStr", f, "Ptr*", &kd := 0)     ; IMMDeviceEnumerator::GetDevice
                    try {
                        ComCall(3, kd, "Ptr", LidGuid("{28F54685-06FD-11D2-B27A-00A0C9223196}"), "UInt", 23, "Ptr", 0, "Ptr*", &ks := 0)   ; Activate(IKsControl)
                        try {
                            ComCall(3, ks, "Ptr", prop, "UInt", 24, "Ptr", 0, "UInt", 0, "UInt*", &ret := 0)    ; KsProperty
                            ok++
                        } catch as e
                            Log("Bluetooth: драйвер отказал (" e.Message ") — " f)
                        ObjRelease(ks)
                    }
                    ObjRelease(kd)
                }
            }
        }
        return ok
    }
}
; ======================= log, safe start, watchdog (same block in every widget) =======================
; The log (%APPDATA%\<Name>\log.txt) shows what happened at startup on a computer we cannot look at.
Log(msg) {
    LOG_FILE := SETTINGS_DIR "\log.txt"
    try {
        DirCreate(SETTINGS_DIR)
        if (FileExist(LOG_FILE) && FileGetSize(LOG_FILE) > 200000) {
            try FileDelete(LOG_FILE ".old")
            FileMove(LOG_FILE, LOG_FILE ".old")
        }
        FileAppend(FormatTime(, "yyyy-MM-dd HH:mm:ss") " [" DllCall("GetCurrentProcessId") "] " msg "`r`n", LOG_FILE, "UTF-8")
    }
}

; No error dialog boxes: at logon one can hide behind other windows and the widget looks frozen. Log it instead.
LogUnhandled(e, mode) {
    Log("ОШИБКА: " e.Message " | " e.What " | строка " e.Line (e.Extra != "" ? " | " e.Extra : ""))
    return 1
}

UptimeMin() => Round(DllCall("GetTickCount64", "Int64") / 60000, 1)
ShellReady() => WinExist("ahk_class Shell_TrayWnd") && WinExist("ahk_class Progman")

; At logon the task starts us within seconds, sometimes before the desktop and the taskbar exist: wait for them
; (max 2 min), then start; if starting fails, try again (5 times, every 15 s).
SafeStart(cls) {
    OnError(LogUnhandled)
    OnExit((reason, code) => (Log("выход: " reason), 0))
    Log("старт " APP_NAME " " APP_VER ", с включения Windows " UptimeMin() " мин, мониторов " MonitorGetCount() ", DPI " A_ScreenDPI)
    t0 := A_TickCount
    while (!ShellReady() && A_TickCount - t0 < 120000)
        Sleep 1000
    if (A_TickCount - t0 > 1500)
        Log("ждал рабочий стол " Round((A_TickCount - t0) / 1000) " с" (ShellReady() ? "" : ", так и не дождался"))
    Loop 5 {
        try {
            cls.Start()
            WinGetPos(&x, &y, &w, &h, cls.hwnd)
            Log("виджет показан: " x "," y " " w "x" h)
            SetTimer(Watchdog.Bind(cls), 30000)
            OnMessage(DllCall("RegisterWindowMessage", "Str", "TaskbarCreated", "UInt"), TaskbarCreated.Bind(cls))
            return
        } catch as e {
            Log("не запустился (попытка " A_Index "): " e.Message " | строка " e.Line)
            try cls.gui.Destroy()
            cls.gui := 0, cls.hwnd := 0
            Sleep 15000
        }
    }
    Log("так и не запустился, выхожу")
    ExitApp
}

TaskbarCreated(cls, *) {
    Log("панель задач запущена заново")
    SetTimer(() => cls.Render(), -1000)
}

; Every 30 s: the window must be shown and lie on some screen; otherwise show it again. Once an hour: "работает" in the log.
Watchdog(cls) {
    static lastAlive := 0
    if (A_TickCount - lastAlive > 3600000) {
        lastAlive := A_TickCount
        Log("работает")
    }
    h := cls.hwnd
    if !h
        return
    if !DllCall("IsWindowVisible", "Ptr", h) {
        Log("окно было скрыто, показываю снова")
        cls.gui.Show("NA")
        cls.Render()
        return
    }
    WinGetPos(&x, &y, &w, &hh, h)
    Loop MonitorGetCount() {
        MonitorGetWorkArea(A_Index, &l, &t, &r, &b)
        if (x + 20 >= l && x + 20 < r && y + 20 >= t && y + 20 < b)
            return
    }
    MonitorGetWorkArea(MonitorGetPrimary(), &l, &t, &r, &b)
    nx := r - w - 16, ny := t + 16
    Log("окно за пределами экранов (" x "," y "), переношу на " nx "," ny)
    WinMove(nx, ny, , , h)
    cls.Render()
}
; ======================= the widget =======================
class Widget {
    static gui := 0, hwnd := 0, sc := 1, W := 0, H := 0
    static isOn := true, hover := -1, pressed := -1, sliding := false, tracking := false
    static lidOpen := -1, lidClosedAt := 0      ; last lid state Windows reported (-1 = not yet), when it was closed
    static hasLid := false, lidAC := -1, lidDC := -1, lidPend := -1, fastOn := false, fsSetting := false, fsPolicy := "", rLid := [0, 0, 0, 0], rFast := [0, 0, 0, 0]
    static rMain := [0, 0, 0, 0], rHours := [[0, 0, 0, 0], [0, 0, 0, 0], [0, 0, 0, 0]], rSlider := [0, 0, 0, 0]
    static trackX0 := 0, trackX1 := 0
    static fMain := 0, fSub := 0, fBtn := 0, fVer := 0
    static rUpd := [0, 0, 0, 0], updBusy := false
    ; calendar (top part)
    static CAL_H := 294                                ; height of the calendar part, 96-DPI pixels
    static diskFree := -1, diskTotal := 0, rDisk := [0, 0, 0, 0]   ; drive C, bytes (read every 5 s)
    static rLang := [[0, 0, 0, 0], [0, 0, 0, 0], [0, 0, 0, 0]]     ; language buttons LV / RU / ENG (top right)
    ; folding block "Звук и Bluetooth" (3.12): always folded at start; EXT_HEAD = its header, EXT_ROWS = the three rows
    static EXT_HEAD := 26, EXT_ROWS := 96
    static extOpen := false, extShift := 0              ; extShift: how far the widget moved up to make room for the open block
    static extUp := false, extRead := false, moveTo := 0    ; rows above the header; devices read at least once; place for the next Render
    static rExt := [0, 0, 0, 0], rSnd := [0, 0, 0, 0], rMic := [0, 0, 0, 0], rBt := [0, 0, 0, 0]
    static sndName := "", micName := "", btState := -1, btNames := "", btBusy := "", btBusyUntil := 0
    static today := "", shownY := 0, shownM := 0
    static rPrev := [0, 0, 0, 0], rNext := [0, 0, 0, 0], rTitle := [0, 0, 0, 0]
    static fBig := 0, fMonth := 0, fDay := 0, fDayB := 0, fWeek := 0

    static S(v) => v * this.sc

    static Start() {
        Cfg.Load()
        SetLang(Cfg.Lang)
        Gp.Start()
        this.sc := A_ScreenDPI / 96
        this.hasLid := LidPresent()
        for a in A_Args
            if (a = "--show-lid")      ; for testing on a PC without a lid
                this.hasLid := true
        this.ReadLid()
        oldCalPos := RetireOldCalendar()
        this.today := CalToday()
        this.shownY := Integer(SubStr(this.today, 1, 4)), this.shownM := Integer(SubStr(this.today, 5, 2))
        this.ReadDisk()
        ; calendar on top, then the lock part (laptops get a second row: fast startup; every PC: the drive C row)
        this.W := RoundEven(272 * this.sc), this.H := this.CalcH()
        this.fMain := Gp.Font("Segoe UI Semibold", 15 * this.sc)
        this.fSub := Gp.Font("Segoe UI", 12 * this.sc)
        this.fBtn := Gp.Font("Segoe UI Semibold", 13 * this.sc)
        this.fVer := Gp.Font("Segoe UI", 10 * this.sc)
        this.fBig := Gp.Font("Segoe UI Semibold", 20 * this.sc)
        this.fMonth := Gp.Font("Segoe UI Semibold", 15 * this.sc)
        this.fDay := Gp.Font("Segoe UI", 14 * this.sc)
        this.fDayB := Gp.Font("Segoe UI Semibold", 14 * this.sc)
        this.fWeek := Gp.Font("Segoe UI Semibold", 13 * this.sc)

        g := Gui("-Caption +ToolWindow +E0x80000 -DPIScale" (Cfg.TopMost ? " +AlwaysOnTop" : ""), APP_TITLE)
        this.gui := g, this.hwnd := g.Hwnd

        ; position: saved one if it is on some screen, else bottom-right of the primary work area
        x := Cfg.X, y := Cfg.Y, visible := false
        if (Cfg.X != -2147483648) {
            Loop MonitorGetCount() {
                MonitorGetWorkArea(A_Index, &l, &t, &r, &b)
                if (x + 20 >= l && x + 20 < r && y + 20 >= t && y + 20 < b) {
                    visible := true
                    x := Max(l, Min(x, r - this.W)), y := Max(t, Min(y, b - this.H))   ; keep fully inside the work area
                }
            }
        }
        if !visible {
            MonitorGetWorkArea(MonitorGetPrimary(), &l, &t, &r, &b)
            x := r - this.W - Integer(16 * this.sc), y := b - this.H - Integer(16 * this.sc)
        }
        ; rows added later (lid / fast startup row, drive C row) make the widget 32 px taller each: the first time,
        ; grow upwards so it does not cover what is below. A fresh install (no saved place) only writes the mark.
        for mk in [["lid-row.txt", 32], ["disk-row.txt", 32], ["ext-row.txt", this.EXT_HEAD]] {
            if !FileExist(SETTINGS_DIR "\" mk[1]) {
                if (Cfg.X != -2147483648)
                    y -= RoundEven(mk[2] * this.sc)
                try {
                    DirCreate(SETTINGS_DIR)
                    FileAppend("1", SETTINGS_DIR "\" mk[1])
                }
            }
        }
        ; 3.0: the first time with the built-in calendar, take the place of the old calendar (or grow upwards)
        if !FileExist(SETTINGS_DIR "\calendar-merged.txt") {
            if IsObject(oldCalPos)
                x := oldCalPos[1], y := oldCalPos[2]
            else if (Cfg.X != -2147483648)
                y -= RoundEven(this.CAL_H * this.sc)
            try {
                DirCreate(SETTINGS_DIR)
                FileAppend("1", SETTINGS_DIR "\calendar-merged.txt")
            }
        }
        ; keep the (now taller) widget fully inside the work area of the screen it is on
        mon := MonitorGetPrimary()
        Loop MonitorGetCount() {
            MonitorGetWorkArea(A_Index, &l, &t, &r, &b)
            if (x + 20 >= l && x + 20 < r && y + 20 >= t && y + 20 < b)
                mon := A_Index
        }
        MonitorGetWorkArea(mon, &l, &t, &r, &b)
        x := Max(l, Min(x, r - this.W)), y := Max(t, Min(y, b - this.H))
        if (x != Cfg.X || y != Cfg.Y) {
            Cfg.X := x, Cfg.Y := y
            Cfg.Save()
        }
        relocked := this.RelockIfRestarted(FileExist(SETTINGS_DIR "\updated.txt") != "")
        this.Check()
        g.Show("NA x" x " y" y " w" this.W " h" this.H)
        this.Render()
        A_IconHidden := false
        this.UpdateTray(true)
        Updater.Start()
        v := Updater.TakeUpdatedMarker()
        if Updater.ReportManualUpdate(v)        ; updated by the arrow: a window with old/new version and time
            Log("обновление вручную: установлена " v)
        else if (v != "")
            TrayTip(Tr("@tray_updated", v), Tr(APP_TITLE), "Iconi")
        else if relocked
            TrayTip(Tr("@tray_relocked"), Tr(APP_TITLE), "Iconi")
        SetTimer(ObjBindMethod(this, "PromoteTrayIcon"), -10000)
        SetTimer(ObjBindMethod(this, "PromoteTrayIcon"), -60000)
        if this.hasLid
            SetTimer(ObjBindMethod(this, "LidTaskAtStart"), -20000)

        OnMessage(0x201, ObjBindMethod(this, "OnLDown"))
        OnMessage(0x203, ObjBindMethod(this, "OnLDbl"))
        OnMessage(0x202, ObjBindMethod(this, "OnLUp"))
        OnMessage(0x200, ObjBindMethod(this, "OnMove"))
        OnMessage(0x2A3, ObjBindMethod(this, "OnLeave"))
        OnMessage(0x20A, ObjBindMethod(this, "OnWheel"))
        OnMessage(0x205, ObjBindMethod(this, "OnRUp"))
        OnMessage(0x20, ObjBindMethod(this, "OnSetCursor"))
        OnMessage(0x218, ObjBindMethod(this, "OnSystemChange"))   ; WM_POWERBROADCAST
        if this.hasLid      ; lid close/open notifications (logged; Windows also sends the current state right away)
            DllCall("RegisterPowerSettingNotification", "Ptr", this.hwnd, "Ptr", LidGuid("{BA3E0F4D-B817-4094-A2D1-D56379E6A0F3}"), "UInt", 0, "Ptr")
        OnMessage(0x1E, ObjBindMethod(this, "OnSystemChange"))    ; WM_TIMECHANGE
        OnMessage(0x7E, ObjBindMethod(this, "OnSystemChange"))    ; WM_DISPLAYCHANGE
        OnMessage(0x219, ObjBindMethod(this, "OnDeviceChange"))   ; WM_DEVICECHANGE: a sound or Bluetooth device came or went
        SetTimer(ObjBindMethod(this, "Tick"), 5000)
    }

    ; calendar on top, then the lock part (laptops get a second row: fast startup; every PC: the drive C row),
    ; then the header of the folding block "Звук и Bluetooth" and, when it is open, its three rows
    static CalcH() => RoundEven((this.CAL_H + 134 + 32 + (this.hasLid ? 32 : 0) + 32 + this.EXT_HEAD + (this.extOpen ? this.EXT_ROWS : 0)) * this.sc)

    static Tick() {
        this.Check()
        this.ReadLid()
        this.ReadDisk()
        if this.extOpen
            this.ReadExt()
        t := CalToday()                     ; new day: the calendar follows it when it showed the current month
        if (t != this.today) {
            if (this.shownY = Integer(SubStr(this.today, 1, 4)) && this.shownM = Integer(SubStr(this.today, 5, 2)))
                this.shownY := Integer(SubStr(t, 1, 4)), this.shownM := Integer(SubStr(t, 5, 2))
            this.today := t
        }
        this.Render()
    }

    ; ---------- calendar ----------
    static AddMonths(n) {
        m := this.shownY * 12 + (this.shownM - 1) + n
        this.shownY := m // 12, this.shownM := Mod(m, 12) + 1
        this.Render()
    }
    static GoToday() {
        this.today := CalToday()
        this.shownY := Integer(SubStr(this.today, 1, 4)), this.shownM := Integer(SubStr(this.today, 5, 2))
        this.Render()
    }

    static OnSystemChange(wParam, lParam, msg, hwnd) {
        ; WM_POWERBROADCAST / PBT_POWERSETTINGCHANGE for the lid switch: write every close/open to the log,
        ; so we can see later whether Windows noticed the lid when the action did not happen
        if (msg = 0x218 && wParam = 0x8013 && lParam) {
            gs := Buffer(80, 0)
            DllCall("ole32\StringFromGUID2", "Ptr", lParam, "Ptr", gs, "Int", 40)
            if (StrGet(gs) = "{BA3E0F4D-B817-4094-A2D1-D56379E6A0F3}") {
                open := NumGet(lParam, 20, "UInt") ? 1 : 0
                prev := this.lidOpen, this.lidOpen := open
                this.ReadLid()
                Log("крышка " (open ? "открыта" : "ЗАКРЫТА") " (действие: сеть " LidName(this.lidAC) ", батарея " LidName(this.lidDC)
                    . ", питание " (PowerOnBattery() ? "батарея" : "сеть") ")")
                ; a real close (not the state Windows sends right after registering) with "shut down": make sure it happens
                if (!open && prev = 1 && (PowerOnBattery() ? this.lidDC : this.lidAC) = 3) {
                    this.lidClosedAt := A_TickCount
                    SetTimer(ObjBindMethod(this, "LidEnforce"), -LID_GRACE_MS)
                }
                return 1
            }
        }
        SetTimer(ObjBindMethod(this, "Tick"), -200)
    }

    ; The lid was closed with "shut down" LID_GRACE_MS ago and we are still running: Windows has not shut down. Do it.
    ; Not when the lid is open again, and not when we were frozen in standby meanwhile (the system task covers standby).
    static LidEnforce() {
        late := A_TickCount - this.lidClosedAt
        if (this.lidOpen != 0 || late > LID_GRACE_MS + 10000)
            return
        LidRead(&ac, &dc)
        if ((PowerOnBattery() ? dc : ac) != 3)
            return
        Log("крышка закрыта " Round(late / 1000) " с, а Windows не выключила ноутбук — выключаю сам")
        try Run('"' EnvGet("SystemRoot") '\System32\shutdown.exe" /s /f /t 0', , "Hide")
        catch
            Shutdown(13)        ; shut down + force + power off
    }

    ; 20 s after start on laptops: log whether the lid task is there (and its last line); after the update that brought it,
    ; offer it once when the lid is set to "shut down".
    static LidTaskAtStart() {
        ok := LidTaskOk()
        last := ""
        try {
            lines := StrSplit(Trim(FileRead(LIDTASK_LOG, "UTF-8"), "`r`n"), "`n", "`r")
            last := lines[lines.Length]
        }
        Log("задача крышки: " (ok ? "стоит" : "не стоит") (last != "" ? "; её последняя запись: " last : ""))
        if (ok || A_ScriptFullPath != INSTALLED_SCRIPT || Cfg.LidTaskAsked >= LIDTASK_VER)
            return
        this.ReadLid()
        if !(this.lidAC = 3 || this.lidDC = 3)
            return
        Cfg.LidTaskAsked := LIDTASK_VER
        Cfg.Save()
        LidTaskOffer("после обновления")
    }

    ; Reads the live Windows state; turns the lock back on when the timer has run out.
    static Check() {
        this.isOn := LockIsOn()
        if (this.isOn && this.KeepOffForLid())
            this.isOn := LockIsOn()
        if (!this.isOn && Cfg.OffUntilUtc > 0 && UtcTicksNow() >= Cfg.OffUntilUtc) {
            LockTurnOn()
            Cfg.OffBoot := 0            ; the timer brought the lock back: that is wanted, KeepOffForLid leaves it alone
            this.isOn := LockIsOn()
        }
        if this.isOn {
            if (Cfg.OffUntilUtc != 0 || Cfg.OffSlot != 0) {
                Cfg.OffUntilUtc := 0, Cfg.OffSlot := 0
                Cfg.Save()
            }
            LockReleaseAwake()
        } else
            LockKeepAwake()
    }

    ; Lid = "Ничего не делать": the lock stays off without a time limit (Jan, 01.12.2026). After a restart Windows can
    ; switch the screen saver back on by itself: the registry still says "off", Windows answers "on" (ThinkPad P14s,
    ; 11.12.2026 - the widget then showed "Блокировка вкл." although nobody had switched it on). OffBoot != 0 means the lock
    ; was switched off in the widget and not switched on in it since, so here it is switched off again.
    static keepOffLogged := 0
    static KeepOffForLid() {
        if !(this.hasLid && this.lidAC = 0 && this.lidDC = 0 && Cfg.OffBoot != 0 && Cfg.OffUntilUtc = 0 && Cfg.OffSlot = 0)
            return false
        LockTurnOff()
        if (this.keepOffLogged < 3) {
            this.keepOffLogged += 1
            Log("крышка «Ничего не делать»: Windows сама включила блокировку — снята снова, без срока")
        }
        return true
    }

    static DoOn() {
        LockTurnOn()
        Cfg.OffUntilUtc := 0, Cfg.OffSlot := 0, Cfg.OffBoot := 0
        Cfg.Save()
        this.Check(), this.Render()
    }

    ; When Windows was started (UTC, to the minute). GetTickCount64 keeps counting during sleep,
    ; so the stamp only changes after a real restart.
    static BootStamp() {
        up := DllCall("GetTickCount64", "Int64") // 1000
        return Integer(FormatTime(DateAdd(A_NowUTC, -up, "Seconds"), "yyyyMMddHHmm"))
    }

    static SameBoot(stamp) => stamp > 0 && Abs(DateDiff(stamp "00", this.BootStamp() "00", "Minutes")) <= 2

    ; Lock is off but was switched off before the last restart (or outside the widget): switch it back on.
    ; A restart of the widget itself (daily update, «Закрыть» and start again) keeps the lock as it was.
    static RelockIfRestarted(justUpdated := false) {
        if (!Cfg.RelockAfterBoot || LockIsOn() || this.SameBoot(Cfg.OffBoot))
            return false
        if (this.hasLid && this.lidAC = 0 && this.lidDC = 0)    ; lid = "Ничего не делать": the lock stays off (Jan, 01.12.2026)
            return false
        if (justUpdated && Cfg.OffBoot = 0) {     ; switched off by an older version (no stamp) and just updated: same session
            Cfg.OffBoot := this.BootStamp()
            Cfg.Save()
            return false
        }
        LockTurnOn()
        Cfg.OffUntilUtc := 0, Cfg.OffSlot := 0, Cfg.OffBoot := 0
        Cfg.Save()
        return true
    }

    static ToggleRelock() {
        Cfg.RelockAfterBoot := Cfg.RelockAfterBoot ? 0 : 1
        if (Cfg.RelockAfterBoot && !LockIsOn())
            Cfg.OffBoot := this.BootStamp()     ; current switch-off still counts for this session
        Cfg.Save()
    }

    ; slot 0 = no time limit; slot 1..3 = timer button
    static DoOff(slot) {
        Cfg.OffBoot := this.BootStamp()
        Cfg.OffSlot := slot
        Cfg.OffUntilUtc := slot > 0 ? UtcTicksNow() + Cfg.Slots[slot] * 600000000 : 0
        Cfg.Save()
        LockTurnOff()
        this.Check(), this.Render()
    }

    ; ---------- custom time for a timer button (right-click on it) ----------
    ; Dialog: a number + "минуты" / "часы". Opened by right-click on a timer button or from the menu.
    static slotDlg := 0

    static EditSlot(i, *) {     ; * : menu callbacks pass extra arguments
        if this.slotDlg {
            try this.slotDlg.Destroy()
            this.slotDlg := 0
        }
        self := this                      ; used inside the nested functions below
        cur := Cfg.Slots[i]
        inHours := Mod(cur, 60) = 0
        d := Gui("+AlwaysOnTop -MinimizeBox -MaximizeBox", Tr("Блокировка экрана — кнопка {1}", i))
        this.slotDlg := d
        d.SetFont("s10", "Segoe UI")
        d.MarginX := 16, d.MarginY := 14
        d.AddText("xm", Tr("Кнопка {1} сейчас снимает блокировку на {2}.", i, SlotLong(cur)))
        d.AddText("xm y+12", Tr("На сколько снимать:"))
        num := d.AddEdit("xm y+6 w90 Number Limit5", inHours ? cur // 60 : cur)
        d.AddUpDown("Range1-43200 0x80", inHours ? cur // 60 : cur)     ; 0x80 = no thousands separator
        rMin := d.AddRadio("x+14 yp+4" (inHours ? "" : " Checked"), Tr("минуты"))
        rHour := d.AddRadio("x+12 yp" (inHours ? " Checked" : ""), Tr("часы"))
        err := d.AddText("xm y+14 w300 cC03030", "")
        ok := d.AddButton("xm y+6 w100 Default", Tr("ОК"))
        cancel := d.AddButton("x+10 yp w100", Tr("Отмена"))

        close := (*) => (self.slotDlg := 0, d.Destroy())
        save(*) {
            n := IsInteger(num.Value) ? Integer(num.Value) : 0
            mins := rHour.Value ? n * 60 : n
            if (n < 1) {
                err.Value := Tr("Введите число больше нуля.")
                return
            }
            if (mins > MAX_SLOT_MIN) {
                err.Value := Tr("Не больше 30 дней (720 часов).")
                return
            }
            Cfg.Slots[i] := mins
            Cfg.Save()
            close()
            self.Render()
        }
        ok.OnEvent("Click", save)
        cancel.OnEvent("Click", close)
        d.OnEvent("Escape", close)
        d.OnEvent("Close", close)
        d.Show("AutoSize Center")
        num.Focus()
        SendMessage(0xB1, 0, -1, num)   ; EM_SETSEL: select the number so typing replaces it
    }

    static ResetSlots() {
        Loop 3
            Cfg.Slots[A_Index] := DEFAULT_SLOTS[A_Index]
        Cfg.Save()
        this.Render()
    }

    ; ---------- tray icon ----------
    static trayKey := ""

    static StatusText() {
        if this.isOn
            return Tr("включена")
        if (Cfg.OffUntilUtc > 0)
            return Tr("выключена до {1}", FormatTime(TicksToLocal(Cfg.OffUntilUtc), "HH:mm"))
        return Tr("выключена без срока")
    }

    static UpdateTray(force := false) {
        if A_IconHidden
            return
        A_IconTip := Tr(APP_TITLE) ": " this.StatusText()
        key := LANG "|" this.isOn "|" Cfg.OffSlot "|" Cfg.Slots[1] "|" Cfg.Slots[2] "|" Cfg.Slots[3]
        if (!force && key = this.trayKey)
            return
        this.trayKey := key
        TraySetIcon("HICON:" this.MakeIcon(this.isOn))
        m := A_TrayMenu
        m.Delete()
        show := Tr("Показать поверх окон")
        m.Add(show, (*) => this.BringToFront())
        m.Default := show
        m.ClickCount := 1
        m.Add()
        if this.isOn
            m.Add(Tr("Выключить блокировку (без срока)"), (*) => this.DoOff(0))
        else
            m.Add(Tr("Включить блокировку"), (*) => this.DoOn())
        Loop 3 {
            i := A_Index
            name := Tr("Снять на {1}", SlotLong(Cfg.Slots[i])) Format("{:" i "}", "")   ; trailing spaces keep equal names apart
            m.Add(name, this.TraySlot.Bind(this, i))
            if (!this.isOn && Cfg.OffSlot = i)
                m.Check(name)
        }
        m.Add()
        m.Add(Tr("Закрыть кнопку (до следующего входа)"), (*) => ExitApp())
    }

    static TraySlot(i, *) => this.DoOff(i)

    ; Windows 11 hides new tray icons under "^": show ours on the taskbar once (the user may hide it again later).
    static PromoteTrayIcon() {
        if Cfg.TrayPromoted
            return
        Loop Reg "HKCU\Control Panel\NotifyIconSettings", "K" {
            k := A_LoopRegKey "\" A_LoopRegName
            if (RegRead(k, "ExecutablePath", "") = A_AhkPath) {
                try RegWrite(1, "REG_DWORD", k, "IsPromoted")
                Cfg.TrayPromoted := 1
            }
        }
        if Cfg.TrayPromoted
            Cfg.Save()
    }

    static BringToFront() {
        h := this.hwnd
        WinShow(h)
        DllCall("SetWindowPos", "Ptr", h, "Ptr", -1, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x13)   ; HWND_TOPMOST
        if !Cfg.TopMost
            DllCall("SetWindowPos", "Ptr", h, "Ptr", -2, "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x13) ; back to normal, stays on top of the others
        try WinActivate(h)
        this.Render()
    }

    ; small rounded square, green (lock on) or red (off), with a white padlock
    static MakeIcon(on) {
        n := Max(16, DllCall("GetSystemMetrics", "Int", 49))   ; SM_CXSMICON
        k := n / 16
        bmp := 0, g := 0, hicon := 0
        DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", n, "Int", n, "Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", &bmp)
        DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", bmp, "Ptr*", &g)
        DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", g, "Int", 4)
        DllCall("gdiplus\GdipGraphicsClear", "Ptr", g, "UInt", 0)
        Gp.FillRounded(g, on ? ARGB(255, 38, 160, 92) : ARGB(255, 214, 64, 64), 0, 0, n, n, 3.5 * k)
        white := ARGB(255, 255, 255, 255)
        bw := 9 * k, bh := 7 * k, bx := (n - bw) / 2, by := 7.5 * k
        sw := 5.6 * k, sx := bx + (bw - sw) / 2, top := 2.6 * k
        if !on
            sx += 3.2 * k
        p := Gp.Pen(white, 1.7 * k, true)
        Gp.Arc(g, p, sx, top, sw, sw, 180, 180)
        Gp.Line(g, p, sx + sw, top + sw / 2, sx + sw, by)
        Gp.Line(g, p, sx, top + sw / 2, sx, on ? by : by - 2 * k)
        DllCall("gdiplus\GdipDeletePen", "Ptr", p)
        Gp.FillRounded(g, white, bx, by, bw, bh, 1.5 * k)
        DllCall("gdiplus\GdipCreateHICONFromBitmap", "Ptr", bmp, "Ptr*", &hicon)
        DllCall("gdiplus\GdipDeleteGraphics", "Ptr", g)
        DllCall("gdiplus\GdipDisposeImage", "Ptr", bmp)
        return hicon
    }

    static SetTransparency(t) {
        Cfg.Transparency := Max(0, Min(MAX_TR, t))
        Cfg.Save()
        this.Render()
    }

    ; ---------- menu ----------
    static OnRUp(wParam, lParam, msg, hwnd) {
        if (hwnd != this.hwnd)
            return
        this.XY(lParam, &x, &y)
        hit := this.HitTest(x, y)
        if (hit = BTN_LID)
            SetTimer(ObjBindMethod(this, "ShowLidMenu"), -1)
        else if (hit = BTN_FAST)
            SetTimer(ObjBindMethod(this, "ShowFastMenu"), -1)
        else if (hit = BTN_SND || hit = BTN_MIC)
            SetTimer(this.ShowSndMenu.Bind(this, hit = BTN_SND ? 0 : 1), -1)
        else if (hit = BTN_BT)
            SetTimer(ObjBindMethod(this, "ShowBtMenu"), -1)
        else if (hit >= 1 && hit <= 3)
            SetTimer(this.EditSlot.Bind(this, hit), -1)
        else
            SetTimer(ObjBindMethod(this, "ShowMenu"), -1)
        return 0
    }

    static ShowMenu() {
        m := Menu()
        m.Add(Tr("Календарь: сегодня"), (*) => this.GoToday())
        m.Add(Tr("Проверить обновление (версия {1})", APP_VER), (*) => SetTimer(ObjBindMethod(Updater, "Manual"), -1))
        m.Add()
        nOn := Tr("Включить блокировку сейчас"), nOff := Tr("Снять блокировку без срока")
        m.Add(nOn, (*) => this.DoOn())
        m.Add(nOff, (*) => this.DoOff(0))
        if this.isOn
            m.Disable(nOn)
        if !(this.isOn || Cfg.OffUntilUtc != 0)
            m.Disable(nOff)
        m.Add()
        trMenu := Menu()
        for lv in [0, 20, 40, 60, 80, 95] {
            name := lv "%" (lv = 0 ? Tr(" (непрозрачный)") : lv = 95 ? Tr(" (почти невидимый)") : "")
            trMenu.Add(name, this.MenuTr.Bind(this, lv))
            if (Cfg.Transparency = lv)
                trMenu.Check(name)
        }
        trMenu.Add()
        hint := Tr("Плавно: Ctrl + колесо мыши")
        trMenu.Add(hint, (*) => 0)
        trMenu.Disable(hint)
        m.Add(Tr("Прозрачность фона"), trMenu)
        sl := Menu()
        Loop 3
            sl.Add(Tr("Кнопка {1}: {2} — изменить…", A_Index, SlotLong(Cfg.Slots[A_Index])), this.EditSlot.Bind(this, A_Index))
        sl.Add()
        sl.Add(Tr("Вернуть {1} / {2} / {3}", SlotLabel(DEFAULT_SLOTS[1]), SlotLabel(DEFAULT_SLOTS[2]), SlotLabel(DEFAULT_SLOTS[3])), (*) => this.ResetSlots())
        hint := Tr("Подсказка: правая кнопка мыши по кнопке времени")
        sl.Add(hint, (*) => 0)
        sl.Disable(hint)
        m.Add(Tr("Время кнопок"), sl)
        fs := Menu()
        this.AddFastItems(fs, false)
        m.Add(Tr("Быстрый запуск Windows: {1}", this.FastText()), fs)
        nRelock := Tr("Включать блокировку после перезагрузки"), nTop := Tr("Поверх всех окон"), nAuto := Tr("Запускать вместе с Windows")
        m.Add(nRelock, (*) => this.ToggleRelock())
        if Cfg.RelockAfterBoot
            m.Check(nRelock)
        m.Add(nTop, (*) => this.ToggleTop())
        if Cfg.TopMost
            m.Check(nTop)
        m.Add(nAuto, (*) => this.ToggleAuto())
        if IsAutostart()
            m.Check(nAuto)
        m.Add()
        m.Add(Tr("Закрыть (до следующего входа в Windows)"), (*) => ExitApp())
        if FileExist(INSTALLED_SCRIPT)
            m.Add(Tr("Удалить с компьютера…"), (*) => this.MenuUninstall())
        m.Show()
    }

    static MenuTr(lv, *) => this.SetTransparency(lv)

    ; ---------- interface language (round flag buttons top right) ----------
    static SetLanguage(code) {
        if (code = LANG)
            return
        Cfg.Lang := code
        Cfg.Save()
        SetLang(code)
        Log("язык интерфейса: " code)
        this.UpdateTray(true)
        this.Render()
    }

    ; ---------- folding block "Звук и Bluetooth" (3.12) ----------
    ; Always folded at start. Open: three rows with the real Windows state - where the sound plays, which microphone
    ; is used, Bluetooth (on / off, connected devices). A click on a row opens its list.
    static ReadExt() {
        this.sndName := SndDefaultName(0), this.micName := SndDefaultName(1)
        this.btState := Bt.State()
        names := ""
        if (this.btState = 1)
            for d in Bt.Devices()
                if d.connected
                    names .= (names = "" ? "" : ", ") d.name
        this.btNames := names
        this.extRead := true
        if (this.btBusy != "" && A_TickCount > this.btBusyUntil)
            this.btBusy := ""
    }

    static BtText() {
        if (this.btBusy != "")
            return this.btBusy
        if !this.extRead
            return "…"
        if (this.btState < 0)
            return Tr("нет адаптера")
        if (this.btState = 0)
            return Tr("@bt_off")
        return this.btNames != "" ? this.btNames : Tr("@bt_on")
    }

    ; Opens / folds the block. The widget grows downwards; when there is no room below, it moves up for that time.
    ; The header (the row with the arrow) never moves on the screen, so the mouse stays on it and the next click
    ; folds the block again (3.13; in 3.12 the whole widget slid up and the arrow ran away from under the mouse).
    ; Room below: the rows open downwards. No room below: they open upwards, above the header, and the part of
    ; the widget above them moves up (extUp). The window gets its new place and size in one step, in Render.
    static ToggleExt() {
        open := !this.extOpen
        WinGetPos(&x, &y, , , this.hwnd)
        oldH := this.H
        if open {
            this.extOpen := true
            newH := this.CalcH()
            rowsPx := newH - oldH
            mon := MonitorGetPrimary()
            Loop MonitorGetCount() {
                MonitorGetWorkArea(A_Index, &l, &t, &r, &b)
                if (x + 20 >= l && x + 20 < r && y + 20 >= t && y + 20 < b)
                    mon := A_Index
            }
            MonitorGetWorkArea(mon, &l, &t, &r, &b)
            this.extUp := (y + newH > b) && (y - rowsPx >= t)
            this.extShift := this.extUp ? rowsPx : Max(0, Min(y - t, y + newH - b))
            y -= this.extShift
        } else {
            this.extOpen := false
            y += this.extShift
            this.extShift := 0
        }
        this.H := this.CalcH()
        this.moveTo := [x, y]
        this.Render()
        if !open
            this.extUp := false
        Log("блок «Звук и Bluetooth»: " (open ? "развёрнут" (this.extUp ? " вверх" : " вниз") : "свёрнут"))
        if open
            this.ExtLater(10)       ; shown at once with the last known values; the devices are read right after
    }

    ; Folded: would the rows open upwards (no room below)? The arrow on the header shows the direction.
    static ExtWouldOpenUp() {
        if !this.hwnd
            return false
        WinGetPos(&x, &y, , , this.hwnd)
        rowsPx := RoundEven(this.EXT_ROWS * this.sc)
        Loop MonitorGetCount() {
            MonitorGetWorkArea(A_Index, &l, &t, &r, &b)
            if (x + 20 >= l && x + 20 < r && y + 20 >= t && y + 20 < b)
                return (y + this.H + rowsPx > b) && (y - rowsPx >= t)
        }
        return false
    }

    static extFn := 0
    static ExtLater(ms) {                   ; read the block again a bit later (devices need a moment to settle)
        if !this.extFn
            this.extFn := ObjBindMethod(this, "RefreshExt")
        SetTimer(this.extFn, -ms)
    }
    static RefreshExt() {
        if !this.extOpen
            return
        this.ReadExt()
        this.Render()
    }
    static OnDeviceChange(wParam, lParam, msg, hwnd) {
        if this.extOpen
            this.ExtLater(1500)
    }

    static OpenSettings(uri, *) {
        try Run(uri)
    }

    ; A menu cannot hold two items with one name, and "&" would become an underline.
    static MenuName(used, name) {
        name := StrReplace(name, "&", "&&")
        first := name, n := 1
        while used.Has(name)
            name := first " (" (++n) ")"
        used[name] := 1
        return name
    }

    ; flow: 0 = where the sound plays, 1 = microphone. The check mark is the device Windows uses right now.
    static ShowSndMenu(flow, *) {
        m := Menu(), used := Map()
        h := this.MenuName(used, flow = 0 ? Tr("Куда выводить звук:") : Tr("Какой микрофон использовать:"))
        m.Add(h, (*) => 0)
        m.Disable(h)
        list := SndList(flow)
        for d in list {
            nm := this.MenuName(used, d.name)
            m.Add(nm, this.SetSnd.Bind(this, flow, d.id, d.name))
            if d.def
                m.Check(nm)
        }
        if !list.Length {
            none := "(" Tr("нет устройств") ")"
            m.Add(none, (*) => 0)
            m.Disable(none)
        }
        m.Add()
        m.Add(Tr("Параметры звука…"), this.OpenSettings.Bind(this, "ms-settings:sound"))
        rr := flow = 0 ? this.rSnd : this.rMic
        CoordMode("Menu", "Screen")
        WinGetPos(&wx, &wy, , , this.hwnd)
        m.Show(wx + rr[1], wy + rr[2] + rr[4] + 2)
    }

    static SetSnd(flow, id, name, *) {
        ok := SndSetDefault(id)
        Log((flow = 0 ? "звук: вывод → " : "звук: микрофон → ") name (ok ? "" : " — Windows не переключила"))
        this.ReadExt()
        this.Render()
        if !ok
            TrayTip(Tr("@snd_fail", name), Tr(APP_TITLE), "Icon!")
    }

    static ShowBtMenu(*) {
        m := Menu(), used := Map()
        st := Bt.State()
        if (st < 0) {
            none := Tr("(в этом компьютере нет Bluetooth)")
            m.Add(none, (*) => 0)
            m.Disable(none)
        } else {
            nOn := this.MenuName(used, Tr("@bt_menu_on")), nOff := this.MenuName(used, Tr("@bt_menu_off"))
            m.Add(nOn, (*) => this.SetBt(true))
            m.Add(nOff, (*) => this.SetBt(false))
            m.Check(st = 1 ? nOn : nOff)
            if (st = 1) {
                m.Add()
                h := this.MenuName(used, Tr("Устройства:"))
                m.Add(h, (*) => 0)
                m.Disable(h)
                devs := Bt.Devices()
                for d in devs {
                    nm := this.MenuName(used, d.connected ? Tr("{1} — подключено", d.name) : d.name)
                    m.Add(nm, this.BtDevClick.Bind(this, d))
                    if d.connected
                        m.Check(nm)
                }
                if !devs.Length {
                    none := Tr("(нет сопряжённых устройств)")
                    m.Add(none, (*) => 0)
                    m.Disable(none)
                }
            }
        }
        m.Add()
        m.Add(Tr("Параметры Bluetooth…"), this.OpenSettings.Bind(this, "ms-settings:bluetooth"))
        CoordMode("Menu", "Screen")
        WinGetPos(&wx, &wy, , , this.hwnd)
        m.Show(wx + this.rBt[1], wy + this.rBt[2] + this.rBt[4] + 2)
    }

    static SetBt(on) {
        if (Bt.State() = (on ? 1 : 0))
            return
        this.btBusy := "…", this.btBusyUntil := A_TickCount + 4000
        this.Render()
        ok := Bt.SetState(on)
        Log("Bluetooth: " (on ? "включить" : "выключить") (ok ? "" : " — Windows не выполнила"))
        this.btBusy := ""
        this.ReadExt()
        this.Render()
        if !ok
            TrayTip(Tr("@bt_fail"), Tr(APP_TITLE), "Icon!")
        this.ExtLater(3000)
    }

    ; A click on a paired device: a sound device (speaker, headphones) is connected / disconnected through its
    ; sound driver. Other devices (mouse, keyboard) Windows connects by itself: the settings page is opened.
    static BtDevClick(d, *) {
        if !d.filts.Length {
            this.OpenSettings("ms-settings:bluetooth")
            return
        }
        want := !d.connected
        n := Bt.Connect(d, want)
        Log("Bluetooth: " (want ? "подключить " : "отключить ") d.name ", драйвер принял " n " из " d.filts.Length)
        if !n {
            TrayTip(Tr("@bt_dev_fail", d.name), Tr(APP_TITLE), "Icon!")
            this.OpenSettings("ms-settings:bluetooth")
            return
        }
        this.btBusy := want ? Tr("подключаю…") : Tr("отключаю…"), this.btBusyUntil := A_TickCount + 13000
        this.Render()
        for ms in [2500, 6000, 11000]
            SetTimer(this.BtSettle.Bind(this, d.addr, want, d.name, ms), -ms)
    }

    ; Looks whether the device really got connected / disconnected. While Windows is only trying to connect, it shows
    ; the device as connected for a moment (seen 22.12.2026 with a switched-off speaker): a connection counts
    ; only when it still holds after 6 s; the last look (11 s) says that the device does not answer.
    static BtSettle(addr, want, name, ms, *) {
        if (this.btBusy != "") {
            now := false
            for d in Bt.Devices()
                if (d.addr = addr)
                    now := d.connected
            if (now = want && (!want || ms > 5000)) {
                this.btBusy := ""
                Log("Bluetooth: " name (want ? " подключено" : " отключено"))
            } else if (ms > 10000) {
                this.btBusy := ""
                Log("Bluetooth: " name (want ? " не подключилось (устройство не отвечает)" : " не отключилось"))
                if want
                    TrayTip(Tr("@bt_dev_noconn", name), Tr(APP_TITLE), "Icon!")
            }
        }
        if this.extOpen {
            this.ReadExt()
            this.Render()
        }
    }

    ; ---------- laptop lid ----------
    ; Reads the real Windows state: fast startup on every PC, lid action on laptops.
    static ReadLid() {
        this.fsPolicy := FastStartupPolicy(), this.fsSetting := FastStartupSetting(), this.fastOn := FastStartupActive()
        if !this.hasLid
            return
        LidRead(&ac, &dc)
        this.lidAC := ac, this.lidDC := dc
        ; Written into the power plan, but Windows still works with the old pinned action until the restart (3.10):
        ; the row shows the chosen action with the mark "↻", not the old one.
        this.lidPend := -1
        if !LidPolicyExists() {
            LidRegRead(&rac, &rdc)
            if (rac >= 0 && rac = rdc && (rac != ac || rdc != dc))
                this.lidPend := rac
        }
    }

    static FastText() => this.fastOn ? Tr("включён") : Tr("выключен")

    ; Fast startup choice "Включён / Выключен": the check mark is the real Windows state, read just now.
    static AddFastItems(m, header) {
        this.ReadLid()
        if header {
            h := Tr("Быстрый запуск Windows:")
            m.Add(h, (*) => 0)
            m.Disable(h)
        }
        nOn := Tr("Включён"), nOff := Tr("Выключен")
        m.Add(nOn, (*) => this.SetFastStartup(true))
        m.Add(nOff, (*) => this.SetFastStartup(false))
        m.Check(this.fastOn ? nOn : nOff)
        if (this.fsPolicy != "") {
            m.Disable(nOn), m.Disable(nOff)
            note := Tr("(задано групповой политикой)")
            m.Add(note, (*) => 0)
            m.Disable(note)
        } else if (this.fsSetting && !this.fastOn) {
            note := Tr("(в настройке включён, но гибернация выключена — не действует)")
            m.Add(note, (*) => 0)
            m.Disable(note)
        }
    }

    static SetFastStartup(on) {
        this.ReadLid()
        if (on != this.fastOn)
            this.ToggleFastStartup()
    }
    static LidText() {
        if (this.lidPend >= 0)
            return (this.lidPend = 3 ? Tr("Выключить полностью") : Tr(LidName(this.lidPend))) " ↻"
        if (this.lidAC != this.lidDC)
            return Tr("сеть: {1}, батарея: {2}", Tr(LidName(this.lidAC)), Tr(LidName(this.lidDC)))
        if (this.lidAC = 3)
            return this.fastOn ? Tr("Выключить (не полностью)") : Tr("Выключить полностью")
        return Tr(LidName(this.lidAC))
    }

    static ShowLidMenu() {
        this.ReadLid()
        m := Menu()
        if this.hasLid {
            h := Tr("Что делать при закрытии крышки:")
            m.Add(h, (*) => 0)
            m.Disable(h)
            items := [[3, Tr("Выключить полностью")], [0, Tr("Ничего не делать")], [1, Tr("Сон")]]
            if HibernateAllowed()
                items.Push([2, Tr("Гибернация")])
            for it in items {
                m.Add(it[2], this.SetLid.Bind(this, it[1]))
                if (this.lidPend >= 0 ? this.lidPend = it[1] : (this.lidAC = it[1] && this.lidDC = it[1]))
                    m.Check(it[2])
            }
            if (this.lidPend >= 0) {
                note := Tr("↻ заработает после перезагрузки компьютера")
                m.Add(note, (*) => 0)
                m.Disable(note)
            }
        } else
            this.AddFastItems(m, false)     ; PC without a lid: the top row is fast startup
        CoordMode("Menu", "Screen")
        WinGetPos(&wx, &wy, , , this.hwnd)
        m.Show(wx + this.rLid[1], wy + this.rLid[2] + this.rLid[4] + 2)
    }

    ; Laptops: the separate "Быстрый запуск" row
    static ShowFastMenu() {
        m := Menu()
        this.AddFastItems(m, true)
        CoordMode("Menu", "Screen")
        WinGetPos(&wx, &wy, , , this.hwnd)
        m.Show(wx + this.rFast[1], wy + this.rFast[2] + this.rFast[4] + 2)
    }

    static SetLid(a, *) {
        this.ReadLid()
        if (this.lidPend = a) {       ; already written and waiting for the restart: nothing to do, no windows
            TrayTip(Tr("@lid_pending", Tr(LidName(a))), Tr(APP_TITLE), "Iconi")
            return
        }
        pending := false
        ok := LidWrite(a)
        if !ok {
            ; A group policy pins the lid action (it overrides the power plan). Even after its key is removed, the power service
            ; keeps the pin in memory until the next restart and refuses normal writes ("group policy overrides" - seen 01.12.2026).
            ; So, with admin rights: remove the policy key and write the value straight into the power plan in the registry.
            pol := LidPolicyExists()
            Log("крышка: обычная запись не прошла" (pol ? ", есть закрепление политикой" : ", закрепление в памяти Windows до перезагрузки"))
            ; No question of our own (3.10): choosing the action in the menu is the decision, Windows asks for admin rights itself.
            LidDirectWrite(a, pol)
            Sleep(500)
            LidRead(&ac, &dc)
            ok := ac = a && dc = a
            if !ok {
                ; The power plan in the registry has the new action, but the power service still answers with the old
                ; pinned one: Windows takes the new action at the next restart. That is not a failure.
                LidRegRead(&rac, &rdc)
                if (rac = a && rdc = a)
                    ok := true, pending := true
            }
            Log("крышка: прямая запись " (pending ? "прошла, Windows применит после перезагрузки" : ok ? "прошла" : "не прошла")
                . ", политика " (LidPolicyExists() ? "осталась" : "снята"))
            if (ok && !pending)
                TrayTip(Tr("@lid_written", Tr(LidName(a))), Tr(APP_TITLE), "Iconi")
        }
        this.ReadLid()
        Log("крышка: " LidName(a) (ok ? "" : " — Windows не приняла настройку"))
        this.Render()
        if !ok {
            TrayTip(Tr("@lid_rejected", Tr(LidName(a))) (LidPolicyExists() ? Tr("@lid_rejected_policy") : ""), Tr(APP_TITLE), "Iconx")
            return
        }
        if pending
            TrayTip(Tr("@lid_pending", Tr(LidName(a))), Tr(APP_TITLE), "Iconi")
        if (a = 0) {          ; "Ничего не делать": the laptop keeps working with the lid closed, so the lock goes off without a time limit
            if this.isOn || Cfg.OffUntilUtc > 0
                this.DoOff(0)
            Log("крышка «Ничего не делать»: блокировка снята без срока")
            if !pending
                TrayTip(Tr("@lid_nothing"), Tr(APP_TITLE), "Iconi")
        }
        if (a = 3 && this.fastOn)
            this.ToggleFastStartup()
        if (a = 3)
            LidTaskOffer("выбор в меню", false)
    }

    ; Fast startup on/off (admin rights: Windows asks once). Turning it on also needs hibernation, so that is switched on too.
    ; The result is read back from Windows; only that is reported.
    static ToggleFastStartup() {
        this.ReadLid()
        turnOn := !this.fastOn
        needHib := turnOn && !HibernateAllowed()
        if turnOn
            msg := Tr("@fs_on_ask") (needHib ? Tr("@fs_need_hib") : "")
        else
            msg := Tr("@fs_off_ask")
        ; No question of our own (3.10): Windows asks for admin rights, the result comes as a notice at the clock.
        cmd := 'reg add "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Power" /v HiberbootEnabled /t REG_DWORD /d ' (turnOn ? 1 : 0) ' /f'
        if needHib
            cmd .= " & powercfg /hibernate on"
        try RunWait('*RunAs "' A_ComSpec '" /c ' cmd, , "Hide")
        this.ReadLid()
        ok := this.fastOn = turnOn
        Log("быстрый запуск: просили " (turnOn ? "включить" : "отключить") ", сейчас " (this.fastOn ? "включён" : "выключен"))
        this.Render()
        if ok
            TrayTip(turnOn ? Tr("@fs_on_done") : Tr("@fs_off_done"), Tr(APP_TITLE), "Iconi")
        else
            TrayTip(Tr("@fs_fail", this.FastText()), Tr(APP_TITLE), "Icon!")
    }

    static ToggleTop() {
        Cfg.TopMost := !Cfg.TopMost
        WinSetAlwaysOnTop(Cfg.TopMost ? 1 : 0, this.hwnd)
        Cfg.Save()
    }

    static ToggleAuto() {
        try SetAutostart(!IsAutostart())
        catch as e
            MsgBox(e.Message, APP_TITLE)
    }

    static MenuUninstall() {
        if (MsgBox(Tr("@uninst_ask"), Tr(APP_TITLE), "YesNo Icon?") = "Yes") {
            Uninstall(false)
            ExitApp
        }
    }

    ; ---------- mouse ----------
    static In(r, x, y) => x >= r[1] && x < r[1] + r[3] && y >= r[2] && y < r[2] + r[4]

    static HitTest(x, y) {
        Loop 3
            if this.In(this.rLang[A_Index], x, y)
                return BTN_LANG_LV + A_Index - 1
        if this.In(this.rPrev, x, y)
            return BTN_PREV
        if this.In(this.rNext, x, y)
            return BTN_NEXT
        if this.In(this.rTitle, x, y)
            return BTN_TITLE
        if this.In(this.rUpd, x, y)
            return BTN_UPD
        if this.In(this.rLid, x, y)
            return BTN_LID
        if this.In(this.rFast, x, y)
            return BTN_FAST
        if this.In(this.rDisk, x, y)
            return BTN_DISK
        if this.In(this.rExt, x, y)
            return BTN_EXT
        if this.In(this.rSnd, x, y)
            return BTN_SND
        if this.In(this.rMic, x, y)
            return BTN_MIC
        if this.In(this.rBt, x, y)
            return BTN_BT
        if this.In(this.rMain, x, y)
            return BTN_MAIN
        Loop 3
            if this.In(this.rHours[A_Index], x, y)
                return A_Index
        if this.In(this.rSlider, x, y)
            return BTN_SLIDER
        return BTN_NONE
    }

    static XY(lParam, &x, &y) {
        x := lParam & 0xFFFF, y := (lParam >> 16) & 0xFFFF
        if (x > 0x7FFF)
            x -= 0x10000
        if (y > 0x7FFF)
            y -= 0x10000
    }

    static SlideTo(x) {
        if (this.trackX1 <= this.trackX0)
            return
        f := Max(0, Min(1, (x - this.trackX0) / (this.trackX1 - this.trackX0)))
        t := RoundEven(f * MAX_TR)
        if (t != Cfg.Transparency) {
            Cfg.Transparency := t
            this.Render()
        }
    }

    static OnLDown(wParam, lParam, msg, hwnd) {
        if (hwnd != this.hwnd)
            return
        this.XY(lParam, &x, &y)
        hit := this.HitTest(x, y)
        if (hit = BTN_SLIDER) {
            this.sliding := true
            DllCall("SetCapture", "Ptr", this.hwnd)
            this.SlideTo(x)
            return 0
        }
        if (hit != BTN_NONE) {
            this.pressed := hit
            DllCall("SetCapture", "Ptr", this.hwnd)
            this.Render()
            return 0
        }
        ; drag the window by any empty spot
        DllCall("ReleaseCapture")
        DllCall("SendMessage", "Ptr", this.hwnd, "UInt", 0xA1, "Ptr", 2, "Ptr", 0)
        WinGetPos(&wx, &wy, , , this.hwnd)
        if !this.extUp
            this.extShift := 0      ; moved by hand while the block is open downwards: it stays where it was put
        Cfg.X := wx, Cfg.Y := wy + this.extShift    ; saved is the place of the folded widget (open upwards it stands higher)
        Cfg.Save()
        return 0
    }

    static OnLUp(wParam, lParam, msg, hwnd) {
        if (hwnd != this.hwnd)
            return
        this.XY(lParam, &x, &y)
        if this.sliding {
            this.sliding := false
            DllCall("ReleaseCapture")
            Cfg.Save()
            this.Render()
            return 0
        }
        was := this.pressed
        this.pressed := BTN_NONE
        DllCall("ReleaseCapture")
        if (was != BTN_NONE && this.HitTest(x, y) = was) {
            if (was >= BTN_LANG_LV && was <= BTN_LANG_LV + 2)
                this.SetLanguage(["lv", "ru", "en"][was - BTN_LANG_LV + 1])
            else if (was = BTN_PREV)
                this.AddMonths(-1)
            else if (was = BTN_NEXT)
                this.AddMonths(1)
            else if (was = BTN_TITLE)
                this.GoToday()
            else if (was = BTN_UPD) {
                this.Render()
                if !this.updBusy
                    SetTimer(ObjBindMethod(Updater, "Manual"), -1)
            } else if (was = BTN_LID) {
                this.Render()
                SetTimer(ObjBindMethod(this, "ShowLidMenu"), -1)
            } else if (was = BTN_FAST) {
                this.Render()
                SetTimer(ObjBindMethod(this, "ShowFastMenu"), -1)
            } else if (was = BTN_DISK) {
                this.Render()
                try Run("ms-settings:storagesense")      ; Settings → System → Storage
            } else if (was = BTN_EXT) {
                this.ToggleExt()
            } else if (was = BTN_SND || was = BTN_MIC) {
                this.Render()
                SetTimer(this.ShowSndMenu.Bind(this, was = BTN_SND ? 0 : 1), -1)
            } else if (was = BTN_BT) {
                this.Render()
                SetTimer(ObjBindMethod(this, "ShowBtMenu"), -1)
            } else if (was = BTN_MAIN) {
                if this.isOn
                    this.DoOff(0)
                else
                    this.DoOn()
            } else
                this.DoOff(was)
        } else
            this.Render()
        return 0
    }

    static OnMove(wParam, lParam, msg, hwnd) {
        if (hwnd != this.hwnd)
            return
        this.XY(lParam, &x, &y)
        if this.sliding {
            this.SlideTo(x)
            return 0
        }
        if !this.tracking {
            tme := Buffer(A_PtrSize = 8 ? 24 : 16, 0)
            NumPut("UInt", tme.Size, tme, 0), NumPut("UInt", 2, tme, 4), NumPut("Ptr", this.hwnd, tme, 8)
            DllCall("TrackMouseEvent", "Ptr", tme)
            this.tracking := true
        }
        h := this.HitTest(x, y)
        if (h != this.hover) {
            this.hover := h
            this.Render()
        }
    }

    static OnLeave(wParam, lParam, msg, hwnd) {
        if (hwnd != this.hwnd)
            return
        this.tracking := false
        if this.sliding
            return
        if (this.hover != BTN_NONE || this.pressed != BTN_NONE) {
            this.hover := BTN_NONE, this.pressed := BTN_NONE
            this.Render()
        }
    }

    static OnWheel(wParam, lParam, msg, hwnd) {
        if (hwnd != this.hwnd)
            return
        delta := (wParam >> 16) & 0xFFFF
        if (delta > 0x7FFF)
            delta -= 0x10000
        if (wParam & 0x8)   ; MK_CONTROL
            this.SetTransparency(Cfg.Transparency + (delta > 0 ? -5 : 5))
        else {              ; the wheel over the calendar turns the months
            MouseGetPos(&mx, &my)
            WinGetPos(&wx, &wy, , , this.hwnd)
            if (my - wy < this.S(this.CAL_H))
                this.AddMonths(delta > 0 ? -1 : 1)
        }
        return 0
    }

    ; A fast second click arrives as a double-click: on the month arrows it turns another month,
    ; on an empty spot of the calendar it goes back to today. Elsewhere: Windows default.
    static OnLDbl(wParam, lParam, msg, hwnd) {
        if (hwnd != this.hwnd)
            return
        this.XY(lParam, &x, &y)
        hit := this.HitTest(x, y)
        if (hit = BTN_PREV)
            return (this.AddMonths(-1), 0)
        if (hit = BTN_NEXT)
            return (this.AddMonths(1), 0)
        if (y < this.S(this.CAL_H) && hit = BTN_NONE)
            return (this.GoToday(), 0)
        return this.OnLDown(wParam, lParam, msg, hwnd)
    }

    static OnSetCursor(wParam, lParam, msg, hwnd) {
        if (wParam != this.hwnd)
            return
        MouseGetPos(&mx, &my)
        WinGetPos(&wx, &wy, , , this.hwnd)
        id := this.HitTest(mx - wx, my - wy) = BTN_NONE ? 32646 : 32649   ; IDC_SIZEALL : IDC_HAND
        DllCall("SetCursor", "Ptr", DllCall("LoadCursor", "Ptr", 0, "Ptr", id, "Ptr"))
        return 1
    }

    ; ---------- drawing (1:1 port of LockForm.Draw) ----------
    static Txt(g, s, font, argb, x, y, w, h, align) => Gp.Text(g, s, font, argb, x, y, w, h, align, this.S(1))

    static DrawPadlock(g, bxX, bxY, bxW, bxH, closed, argb) {
        S := this.S.Bind(this)
        bw := S(18), bh := S(14)
        bx := bxX + (bxW - bw) / 2, by := bxY + bxH / 2 - S(1)
        sw := S(11), sh := S(10)
        sx := bx + (bw - sw) / 2
        if !closed
            sx += S(7)
        p := Gp.Pen(argb, S(2.6), true)
        top := by - sh
        Gp.Arc(g, p, sx, top, sw, sw, 180, 180)
        Gp.Line(g, p, sx + sw, top + sw / 2, sx + sw, by)
        Gp.Line(g, p, sx, top + sw / 2, sx, closed ? by : by - S(4))
        DllCall("gdiplus\GdipDeletePen", "Ptr", p)
        Gp.FillRounded(g, argb, bx, by, bw, bh, S(3))
    }

    static TextWidth(g, s, font) {
        rc := Buffer(16, 0), out := Buffer(16, 0)
        NumPut("Float", 1000, "Float", 100, rc, 8)
        DllCall("gdiplus\GdipMeasureString", "Ptr", g, "WStr", s, "Int", -1, "Ptr", font, "Ptr", rc, "Ptr", 0, "Ptr", out, "Ptr", 0, "Ptr", 0)
        return NumGet(out, 8, "Float")
    }

    ; Circular arrow (refresh) inside r; a soft round backdrop while the mouse is over it.
    static DrawUpdateArrow(g, r, color, hot, btnA) {
        S := this.S.Bind(this)
        cx := r[1] + r[3] / 2, cy := r[2] + r[4] / 2
        if hot
            Gp.FillEllipse(g, ARGB(Min(255, btnA // 2), 255, 255, 255), r[1], r[2], r[3], r[4])
        rad := S(5)
        p := Gp.Pen(color, S(1.6), true)
        Gp.Arc(g, p, cx - rad, cy - rad, 2 * rad, 2 * rad, -60, 290)
        DllCall("gdiplus\GdipDeletePen", "Ptr", p)
        ; arrow head at the end of the arc (angle 230 deg)
        a := 230 * 3.14159265 / 180
        ex := cx + rad * Cos(a), ey := cy + rad * Sin(a)
        hs := S(3.2)
        b := Gp.Brush(color), pts := Buffer(24)
        NumPut("Float", ex - hs, "Float", ey - hs * 0.2, "Float", ex + hs * 0.6, "Float", ey - hs * 1.2, "Float", ex + hs * 0.4, "Float", ey + hs * 0.9, pts)
        DllCall("gdiplus\GdipFillPolygon", "Ptr", g, "Ptr", b, "Ptr", pts, "Int", 3, "Int", 0)
        DllCall("gdiplus\GdipDeleteBrush", "Ptr", b)
    }

    static Chevron(g, r, dir, color) {
        S := this.S.Bind(this)
        cx := r[1] + r[3] / 2, cy := r[2] + r[4] / 2, a := S(4.5)
        pts := [cx - dir * a * 0.5, cy - a, cx + dir * a * 0.5, cy, cx - dir * a * 0.5, cy + a]
        sh := Gp.Pen(ARGB(110, 0, 0, 0), S(2.4), true)
        o := S(1)
        Gp.Lines(g, sh, [pts[1] + o, pts[2] + o, pts[3] + o, pts[4] + o, pts[5] + o, pts[6] + o])
        DllCall("gdiplus\GdipDeletePen", "Ptr", sh)
        p := Gp.Pen(color, S(2.2), true)
        Gp.Lines(g, p, pts)
        DllCall("gdiplus\GdipDeletePen", "Ptr", p)
    }

    ; The week calendar (1:1 port of the old WeekCalendar widget), drawn in the top CAL_H pixels.
    static DrawCalendar(g, W, btnA) {
        S := this.S.Bind(this)
        fg := ARGB(255, 240, 242, 246), dimRGB := [120, 126, 138], dim := ARGB(255, 120, 126, 138)
        weekend := ARGB(255, 255, 140, 140), accent := ARGB(255, 110, 168, 255), accentFill := ARGB(255, 62, 120, 235)
        tdy := this.today

        pad := S(14), y := S(10)
        this.Txt(g, Tr("Неделя {1}", IsoWeek(tdy)), this.fBig, fg, pad, y, W - 2 * pad - S(90), S(34), 0)
        this.DrawLangButtons(g, W - pad + S(2), y + S(17))    ; the year stood here (it is already in the month title)
        y += S(36)

        rowH := S(26)
        this.rPrev := [pad - S(4), y, S(28), rowH]
        this.rNext := [W - pad - S(24), y, S(28), rowH]
        this.rTitle := [pad + S(28), y, W - 2 * pad - S(56), rowH]
        for btn, rr in Map(BTN_PREV, this.rPrev, BTN_NEXT, this.rNext)
            if (this.hover = btn)
                Gp.FillRounded(g, ARGB(Min(255, btnA // 2), 255, 255, 255), rr[1], rr[2], rr[3], rr[4], S(6))
        this.Chevron(g, this.rPrev, -1, fg)
        this.Chevron(g, this.rNext, 1, fg)
        t := this.rTitle
        this.Txt(g, CalMonth(this.shownM) " " this.shownY, this.fMonth, this.hover = BTN_TITLE ? ARGB(255, 140, 190, 255) : fg, t[1], t[2], t[3], t[4], 1)
        y += rowH + S(6)

        weekColW := S(36)
        cellW := (W - 2 * pad - weekColW) / 7
        cellH := S(27)
        gx := pad + weekColW
        this.Txt(g, Tr("Нед"), this.fSub, accent, pad, y, weekColW, S(20), 1)
        Loop 7 {
            i := A_Index - 1
            this.Txt(g, CalDow(A_Index), this.fSub, i >= 5 ? weekend : dim, gx + i * cellW, y, cellW, S(20), 1)
        }
        y += S(22)

        first := Format("{:04}{:02}01", this.shownY, this.shownM)
        d := AddDays(first, -DowMon0(first))
        Loop 6 {
            ry := y + (A_Index - 1) * cellH
            monday := d
            curWeek := tdy >= monday && tdy < AddDays(monday, 7)
            if curWeek
                Gp.FillRounded(g, ARGB(40, 255, 255, 255), pad - S(4), ry + S(1), W - 2 * pad + S(8), cellH - S(2), S(7))
            this.Txt(g, IsoWeek(monday), this.fWeek, curWeek ? fg : accent, pad, ry, weekColW, cellH, 1)
            Loop 7 {
                i := A_Index - 1
                cx := gx + i * cellW
                inMonth := Integer(SubStr(d, 5, 2)) = this.shownM
                isToday := d = tdy
                c := !inMonth ? ARGB(90, dimRGB[1], dimRGB[2], dimRGB[3]) : (i >= 5 ? weekend : fg)
                if isToday {
                    sz := Min(cellW, cellH) - S(3)
                    Gp.FillEllipse(g, accentFill, cx + (cellW - sz) / 2, ry + (cellH - sz) / 2, sz, sz)
                    c := ARGB(255, 255, 255, 255)
                }
                this.Txt(g, Integer(SubStr(d, 7, 2)), isToday ? this.fDayB : this.fDay, c, cx, ry, cellW, cellH, 1)
                d := AddDays(d, 1)
            }
        }
        y += 6 * cellH + S(4)

        this.Txt(g, CalFooter(tdy), this.fSub, dim, pad, y, W - 2 * pad, S(28), 1)
    }

    ; Round language buttons in the colours of the flags with LV / RU / ENG on them (Jan, 11.12.2026).
    ; The chosen one has a white ring, the others are dimmed (brighter under the mouse). right = right edge, cy = centre line.
    static DrawLangButtons(g, right, cy) {
        S := this.S.Bind(this)
        d := S(26), gap := S(5)
        codes := ["lv", "ru", "en"], labels := ["LV", "RU", "ENG"]
        x := right - 3 * d - 2 * gap
        Loop 3 {
            i := A_Index, btn := BTN_LANG_LV + i - 1, y := cy - d / 2
            this.rLang[i] := [x, y, d, d]
            this.DrawFlagCircle(g, codes[i], x, y, d)
            active := LANG = codes[i]
            if (!active && this.hover != btn)
                Gp.FillEllipse(g, ARGB(115, 0, 0, 0), x, y, d, d)
            ring := Gp.Pen(active ? ARGB(255, 255, 255, 255) : ARGB(120, 255, 255, 255), active ? S(2.2) : S(1))
            DllCall("gdiplus\GdipDrawEllipse", "Ptr", g, "Ptr", ring, "Float", x, "Float", y, "Float", d, "Float", d)
            DllCall("gdiplus\GdipDeletePen", "Ptr", ring)
            this.OutlinedText(g, labels[i], x, y, d, d, i = 3 ? S(8.5) : S(10))
            x += d + gap
        }
    }

    static DrawFlagCircle(g, code, x, y, d) {
        path := 0
        DllCall("gdiplus\GdipCreatePath", "Int", 0, "Ptr*", &path)
        DllCall("gdiplus\GdipAddPathEllipse", "Ptr", path, "Float", x, "Float", y, "Float", d, "Float", d)
        DllCall("gdiplus\GdipSetClipPath", "Ptr", g, "Ptr", path, "Int", 0)
        rect(c, rx, ry, rw, rh) {
            b := Gp.Brush(c)
            DllCall("gdiplus\GdipFillRectangle", "Ptr", g, "Ptr", b, "Float", rx, "Float", ry, "Float", rw, "Float", rh)
            DllCall("gdiplus\GdipDeleteBrush", "Ptr", b)
        }
        white := ARGB(255, 255, 255, 255)
        if (code = "lv") {                        ; Latvia: carmine / white / carmine, 2 : 1 : 2
            rect(ARGB(255, 158, 48, 57), x, y, d, d)
            rect(white, x, y + d * 0.4, d, d * 0.2)
        } else if (code = "ru") {                 ; Russia: white / blue / red
            rect(white, x, y, d, d / 3 + 1)
            rect(ARGB(255, 0, 57, 166), x, y + d / 3, d, d / 3 + 1)
            rect(ARGB(255, 213, 43, 30), x, y + 2 * d / 3, d, d / 3 + 1)
        } else {                                  ; United Kingdom (Union Jack, simplified for a small circle)
            red := ARGB(255, 200, 16, 46)
            rect(ARGB(255, 1, 33, 105), x, y, d, d)
            pw := Gp.Pen(white, d * 0.2)
            Gp.Line(g, pw, x, y, x + d, y + d), Gp.Line(g, pw, x + d, y, x, y + d)
            DllCall("gdiplus\GdipDeletePen", "Ptr", pw)
            pr := Gp.Pen(red, d * 0.07)
            Gp.Line(g, pr, x, y, x + d, y + d), Gp.Line(g, pr, x + d, y, x, y + d)
            DllCall("gdiplus\GdipDeletePen", "Ptr", pr)
            rect(white, x + d * 0.4, y, d * 0.2, d), rect(white, x, y + d * 0.4, d, d * 0.2)
            rect(red, x + d * 0.44, y, d * 0.12, d), rect(red, x, y + d * 0.44, d, d * 0.12)
        }
        DllCall("gdiplus\GdipResetClip", "Ptr", g)
        DllCall("gdiplus\GdipDeletePath", "Ptr", path)
    }

    ; White bold text with a dark outline: readable on any flag colour (white stripes included).
    static OutlinedText(g, s, x, y, w, h, em) {
        fam := 0, fmt := 0, path := 0
        DllCall("gdiplus\GdipCreateFontFamilyFromName", "WStr", "Segoe UI", "Ptr", 0, "Ptr*", &fam)
        DllCall("gdiplus\GdipCreateStringFormat", "Int", 0x1000, "UShort", 0, "Ptr*", &fmt)
        DllCall("gdiplus\GdipSetStringFormatAlign", "Ptr", fmt, "Int", 1)
        DllCall("gdiplus\GdipSetStringFormatLineAlign", "Ptr", fmt, "Int", 1)
        DllCall("gdiplus\GdipCreatePath", "Int", 0, "Ptr*", &path)
        rc := Buffer(16)
        NumPut("Float", x, "Float", y + this.S(0.5), "Float", w, "Float", h, rc)
        DllCall("gdiplus\GdipAddPathString", "Ptr", path, "WStr", s, "Int", -1, "Ptr", fam, "Int", 1, "Float", em, "Ptr", rc, "Ptr", fmt)
        pn := Gp.Pen(ARGB(220, 0, 0, 0), this.S(2.6), true)
        DllCall("gdiplus\GdipSetPenLineJoin", "Ptr", pn, "Int", 2)
        DllCall("gdiplus\GdipDrawPath", "Ptr", g, "Ptr", pn, "Ptr", path)
        DllCall("gdiplus\GdipDeletePen", "Ptr", pn)
        b := Gp.Brush(ARGB(255, 255, 255, 255))
        DllCall("gdiplus\GdipFillPath", "Ptr", g, "Ptr", b, "Ptr", path)
        DllCall("gdiplus\GdipDeleteBrush", "Ptr", b)
        DllCall("gdiplus\GdipDeletePath", "Ptr", path)
        DllCall("gdiplus\GdipDeleteStringFormat", "Ptr", fmt)
        DllCall("gdiplus\GdipDeleteFontFamily", "Ptr", fam)
    }

    ; One "label: value ▾" row (lid action / fast startup); the value is the real Windows state.
    static DrawRow(g, rl, btn, label, value, lw, btnA, fg, dim) {
        S := this.S.Bind(this)
        la := Min(255, btnA * 55 // 100 + (this.hover = btn ? 40 : 0) - (this.pressed = btn ? 40 : 0))
        Gp.FillRounded(g, ARGBc(Max(la, 20), [70, 78, 92]), rl[1], rl[2], rl[3], rl[4], S(7))
        Gp.DrawRounded(g, ARGB(Min(255, btnA // 2), 255, 255, 255), 1, rl[1], rl[2], rl[3], rl[4], S(7))
        lw := Max(lw, this.TextWidth(g, label, this.fSub) + S(4))     ; the label is longer in some languages
        this.Txt(g, label, this.fSub, dim, rl[1] + S(8), rl[2], lw, rl[4], 0)
        this.Txt(g, value, this.fBtn, fg, rl[1] + S(6) + lw, rl[2], rl[3] - S(6) - lw - S(24), rl[4], 0)
        this.Txt(g, "▾", this.fBtn, fg, rl[1] + rl[3] - S(24), rl[2], S(18), rl[4], 1)
    }

    ; ---------- drive C ----------
    static ReadDisk() {
        avail := 0, total := 0, free := 0
        if DllCall("GetDiskFreeSpaceExW", "Str", "C:\", "Int64*", &avail, "Int64*", &total, "Int64*", &free)
            this.diskFree := free, this.diskTotal := total
        else
            this.diskFree := -1, this.diskTotal := 0
    }

    ; free / total: "125,7 / 464 ГБ" (ГБ as in Windows: 1024³ bytes, total rounded down like Settings → Storage)
    static DiskText() {
        if (this.diskTotal <= 0)
            return Tr("нет данных")
        gb := 1024 ** 3
        free := Format("{:.1f}", this.diskFree / gb)
        if (LANG != "en")
            free := StrReplace(free, ".", ",")       ; decimal comma in Russian and Latvian
        return Tr("{1} / {2} ГБ", free, Floor(this.diskTotal / gb))
    }

    ; row with the text and, along its bottom, a bar of the used part: blue, orange below 20 % free, red below 10 % free
    static DrawDisk(g, rl, btnA, fg, dim) {
        S := this.S.Bind(this)
        la := Min(255, btnA * 55 // 100 + (this.hover = BTN_DISK ? 40 : 0) - (this.pressed = BTN_DISK ? 40 : 0))
        Gp.FillRounded(g, ARGBc(Max(la, 20), [70, 78, 92]), rl[1], rl[2], rl[3], rl[4], S(7))
        Gp.DrawRounded(g, ARGB(Min(255, btnA // 2), 255, 255, 255), 1, rl[1], rl[2], rl[3], rl[4], S(7))
        frac := this.diskTotal > 0 ? this.diskFree / this.diskTotal : 1
        c := frac < 0.10 ? [214, 64, 64] : frac < 0.20 ? [230, 160, 40] : [110, 168, 255]
        label := Tr("Диск C:")
        lw := Max(S(58), this.TextWidth(g, label, this.fSub) + S(4))
        this.Txt(g, label, this.fSub, dim, rl[1] + S(8), rl[2] - S(3), lw, rl[4], 0)
        this.Txt(g, this.DiskText(), this.fBtn, frac < 0.10 ? ARGB(255, 255, 130, 130) : fg,
            rl[1] + S(6) + lw, rl[2] - S(3), rl[3] - S(14) - lw, rl[4], 0)
        bx0 := rl[1] + S(9), bx1 := rl[1] + rl[3] - S(9), by := rl[2] + rl[4] - S(5)
        pt := Gp.Pen(ARGB(Min(255, btnA), 34, 38, 48), S(3), true)
        Gp.Line(g, pt, bx0, by, bx1, by)
        DllCall("gdiplus\GdipDeletePen", "Ptr", pt)
        if (this.diskTotal > 0 && frac < 1) {
            pu := Gp.Pen(ARGBc(Min(255, btnA + 60), c), S(3), true)
            Gp.Line(g, pu, bx0, by, bx0 + (1 - frac) * (bx1 - bx0), by)
            DllCall("gdiplus\GdipDeletePen", "Ptr", pu)
        }
    }

    static Render() {
        if !this.hwnd
            return
        W := this.W, H := this.H
        S := this.S.Bind(this)
        fg := ARGB(255, 244, 246, 250), dim := ARGB(255, 205, 212, 222)
        green := [38, 160, 92], red := [214, 64, 64]

        bmp := 0, g := 0
        DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", W, "Int", H, "Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", &bmp)
        DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", bmp, "Ptr*", &g)
        DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", g, "Int", 4)        ; AntiAlias
        DllCall("gdiplus\GdipSetTextRenderingHint", "Ptr", g, "Int", 3)    ; AntiAliasGridFit
        DllCall("gdiplus\GdipGraphicsClear", "Ptr", g, "UInt", 0x00FFFFFF)

        alpha := Max(RoundEven(255 * (100 - Cfg.Transparency) / 100.0), 3)
        Gp.FillRounded(g, ARGB(alpha, 18, 20, 26), 0.5, 0.5, W - 1, H - 1, S(12))
        Gp.DrawRounded(g, ARGB(Min(255, alpha // 2 + 20), 255, 255, 255), 1, 0.5, 0.5, W - 1, H - 1, S(12))
        btnA := 110 + alpha * 145 // 255

        ; ---- week calendar (top part) ----
        calH := S(this.CAL_H)
        this.DrawCalendar(g, W, btnA)
        sepA := Min(255, alpha // 3 + 25)
        ps := Gp.Pen(ARGB(sepA, 255, 255, 255), 1)
        Gp.Line(g, ps, S(14), calH - S(3), W - S(14), calH - S(3))
        DllCall("gdiplus\GdipDeletePen", "Ptr", ps)

        pad := S(8)
        ; ---- lid / fast startup rows: laptops show "Крышка" and, below it, "Быстрый запуск"; PCs without a lid show only "Быстрый запуск" ----
        this.rLid := [pad, calH + pad, W - 2 * pad, S(26)]
        this.DrawRow(g, this.rLid, BTN_LID, this.hasLid ? Tr("Крышка:") : Tr("Быстрый запуск:"), this.hasLid ? this.LidText() : this.FastText(),
            this.hasLid ? S(58) : S(112), btnA, fg, dim)
        top := this.rLid[2] + this.rLid[4] + S(6)
        if this.hasLid {
            this.rFast := [pad, top, W - 2 * pad, S(26)]
            this.DrawRow(g, this.rFast, BTN_FAST, Tr("Быстрый запуск:"), this.FastText(), S(112), btnA, fg, dim)
            top += this.rFast[4] + S(6)
        } else
            this.rFast := [0, 0, 0, 0]
        ; ---- drive C: free / total ----
        this.rDisk := [pad, top, W - 2 * pad, S(26)]
        this.DrawDisk(g, this.rDisk, btnA, fg, dim)
        top += this.rDisk[4] + S(6)
        ; ---- main button ----
        this.rMain := [pad, top, W - 2 * pad, S(54)]
        r := this.rMain
        stateC := this.isOn ? green : red
        mainA := Min(255, btnA + (this.hover = BTN_MAIN ? 30 : 0) - (this.pressed = BTN_MAIN ? 40 : 0))
        Gp.FillRounded(g, ARGBc(mainA, stateC), r[1], r[2], r[3], r[4], S(9))
        this.DrawPadlock(g, r[1] + S(4), r[2], S(40), r[4], this.isOn, ARGB(255, 255, 255, 255))

        if this.isOn {
            l1 := Tr("Блокировка вкл.")
            mins := LockTimeoutMinutes()
            l2 := mins > 0 ? Tr("Пароль после {1} мин простоя", mins) : Tr("Пароль после простоя")
        } else if (Cfg.OffUntilUtc > 0) {
            untilL := TicksToLocal(Cfg.OffUntilUtc)
            l1 := Tr("Выкл. ещё {1}", Left2((Cfg.OffUntilUtc - UtcTicksNow()) / 10000000))
            d := FormatTime(untilL, "yyyyMMdd"), hm := FormatTime(untilL, "HH:mm")
            if (d = FormatTime(A_Now, "yyyyMMdd"))
                l2 := Tr("Вернётся в {1}", hm)
            else if (d = FormatTime(DateAdd(A_Now, 1, "Days"), "yyyyMMdd"))
                l2 := Tr("Вернётся завтра в {1}", hm)
            else
                l2 := Tr("Вернётся {1} в {2}", FormatTime(untilL, "dd.MM"), hm)
        } else {
            l1 := Tr("Блокировка выкл.")
            l2 := Tr("Без срока · нажмите, чтобы включить")
        }
        tx := r[1] + S(46), right := r[1] + r[3]
        this.Txt(g, l1, this.fMain, fg, tx, r[2] + S(5), right - tx - S(6), S(24), 0)
        this.Txt(g, l2, this.fSub, dim, tx, r[2] + S(28), right - tx - S(6), S(20), 0)

        ; ---- timer buttons ----
        ry := r[2] + r[4] + S(6), rh := S(32)
        labelW := S(76)
        this.Txt(g, Tr("Снять на:"), this.fSub, fg, pad + S(2), ry + S(1), labelW, S(17), 0)
        verTxt := "V" APP_VER                        ; updates itself with the widget
        this.Txt(g, verTxt, this.fVer, dim, pad + S(2), ry + S(17), labelW, S(14), 0)
        ; the update arrow right after the version text: check GitHub now
        vw := this.TextWidth(g, verTxt, this.fVer)
        this.rUpd := [pad + S(2) + vw, ry + S(15), S(18), S(18)]
        this.DrawUpdateArrow(g, this.rUpd, this.updBusy ? dim : (this.hover = BTN_UPD ? ARGB(255, 140, 190, 255) : fg),
            this.hover = BTN_UPD || this.pressed = BTN_UPD, btnA)
        gap := S(6)
        bw := (W - 2 * pad - labelW - 2 * gap) / 3
        Loop 3 {
            i := A_Index
            bx := pad + labelW + (i - 1) * (bw + gap)
            this.rHours[i] := [bx, ry, bw, rh]
            active := !this.isOn && Cfg.OffUntilUtc > 0 && Cfg.OffSlot = i
            a := Min(255, (active ? btnA : btnA * 55 // 100) + (this.hover = i ? 40 : 0) - (this.pressed = i ? 40 : 0))
            c := active ? red : [70, 78, 92]
            Gp.FillRounded(g, ARGBc(Max(a, 20), c), bx, ry, bw, rh, S(7))
            Gp.DrawRounded(g, ARGB(Min(255, btnA // 2), 255, 255, 255), 1, bx, ry, bw, rh, S(7))
            this.Txt(g, SlotLabel(Cfg.Slots[i]), this.fBtn, fg, bx, ry, bw, rh, 1)
        }

        ; ---- folding block "Звук и Bluetooth": a header (always) and three rows (when open) ----
        ; Open downwards: header, then the rows. Open upwards (no room below): the rows, then the header -
        ; so the header keeps its place on the screen in both cases.
        ey := ry + rh + S(6)
        rowsY := ey + S(this.EXT_HEAD)                  ; rows below the header
        if (this.extOpen && this.extUp) {
            rowsY := ey                                 ; rows above the header
            ey += S(this.EXT_ROWS)
        }
        this.rExt := [pad, ey, W - 2 * pad, S(20)]
        re := this.rExt
        if (this.hover = BTN_EXT || this.pressed = BTN_EXT)
            Gp.FillRounded(g, ARGBc(Max(Min(255, btnA * 45 // 100 - (this.pressed = BTN_EXT ? 30 : 0)), 20), [70, 78, 92]), re[1], re[2], re[3], re[4], S(6))
        extC := (this.extOpen || this.hover = BTN_EXT) ? fg : dim
        this.Txt(g, Tr("Звук и Bluetooth"), this.fSub, extC, re[1] + S(8), re[2], re[3] - S(40), re[4], 0)
        this.Txt(g, (this.extOpen ? !this.extUp : this.ExtWouldOpenUp()) ? "▴" : "▾", this.fBtn, extC, re[1] + re[3] - S(24), re[2], S(18), re[4], 1)
        ey += S(this.EXT_HEAD)
        if this.extOpen {
            rowW := W - 2 * pad, lwE := S(72)
            this.rSnd := [pad, rowsY, rowW, S(26)]
            this.rMic := [pad, rowsY + S(32), rowW, S(26)]
            this.rBt := [pad, rowsY + S(64), rowW, S(26)]
            noDev := this.extRead ? Tr("нет устройств") : "…"
            this.DrawRow(g, this.rSnd, BTN_SND, Tr("Звук:"), this.sndName != "" ? this.sndName : noDev, lwE, btnA, fg, dim)
            this.DrawRow(g, this.rMic, BTN_MIC, Tr("Микрофон:"), this.micName != "" ? this.micName : noDev, lwE, btnA, fg, dim)
            this.DrawRow(g, this.rBt, BTN_BT, "Bluetooth:", this.BtText(), lwE, btnA, fg, dim)
            if !this.extUp
                ey += S(this.EXT_ROWS)
        } else
            this.rSnd := [0, 0, 0, 0], this.rMic := [0, 0, 0, 0], this.rBt := [0, 0, 0, 0]

        ; ---- transparency slider ----
        sy := ey - S(4)
        this.rSlider := [pad, sy, W - 2 * pad, H - sy - S(2)]
        cy := sy + this.rSlider[4] / 2
        ir := S(6), ix := pad + S(4) + ir
        pn := Gp.Pen(fg, S(1.4))
        DllCall("gdiplus\GdipDrawEllipse", "Ptr", g, "Ptr", pn, "Float", ix - ir, "Float", cy - ir, "Float", 2 * ir, "Float", 2 * ir)
        DllCall("gdiplus\GdipDeletePen", "Ptr", pn)
        b := Gp.Brush(fg)
        DllCall("gdiplus\GdipFillPie", "Ptr", g, "Ptr", b, "Float", ix - ir, "Float", cy - ir, "Float", 2 * ir, "Float", 2 * ir, "Float", 90, "Float", 180)
        DllCall("gdiplus\GdipDeleteBrush", "Ptr", b)
        this.trackX0 := pad + S(26)
        this.trackX1 := W - pad - S(42)
        f := Cfg.Transparency / MAX_TR
        kx := this.trackX0 + f * (this.trackX1 - this.trackX0)
        hot := this.sliding || this.hover = BTN_SLIDER
        pbg := Gp.Pen(ARGB(Min(255, btnA), 90, 98, 112), S(4), true)
        Gp.Line(g, pbg, this.trackX0, cy, this.trackX1, cy)
        DllCall("gdiplus\GdipDeletePen", "Ptr", pbg)
        pf := Gp.Pen(ARGB(Min(255, btnA + 40), 110, 168, 255), S(4), true)
        if (kx > this.trackX0)
            Gp.Line(g, pf, this.trackX0, cy, kx, cy)
        DllCall("gdiplus\GdipDeletePen", "Ptr", pf)
        kr := S(hot ? 8 : 7)
        Gp.FillEllipse(g, ARGB(90, 0, 0, 0), kx - kr + S(1), cy - kr + S(1), 2 * kr, 2 * kr)
        Gp.FillEllipse(g, ARGB(255, 255, 255, 255), kx - kr, cy - kr, 2 * kr, 2 * kr)
        this.Txt(g, Cfg.Transparency "%", this.fSub, fg, this.trackX1 + S(8), sy, W - pad - this.trackX1 - S(8), this.rSlider[4], 2)

        ; ---- push to the layered window ----
        hbm := 0
        DllCall("gdiplus\GdipCreateHBITMAPFromBitmap", "Ptr", bmp, "Ptr*", &hbm, "UInt", 0)
        DllCall("gdiplus\GdipDeleteGraphics", "Ptr", g)
        DllCall("gdiplus\GdipDisposeImage", "Ptr", bmp)
        screen := DllCall("GetDC", "Ptr", 0, "Ptr")
        mem := DllCall("CreateCompatibleDC", "Ptr", screen, "Ptr")
        old := DllCall("SelectObject", "Ptr", mem, "Ptr", hbm, "Ptr")
        WinGetPos(&wx, &wy, , , this.hwnd)
        if IsObject(this.moveTo) {          ; the folding block was opened / folded: new place and new size in the same step
            wx := this.moveTo[1], wy := this.moveTo[2]
            this.moveTo := 0
        }
        pt := Buffer(8), sz := Buffer(8), src := Buffer(8, 0), bl := Buffer(4)
        NumPut("Int", wx, "Int", wy, pt), NumPut("Int", W, "Int", H, sz)
        NumPut("UChar", 0, "UChar", 0, "UChar", 255, "UChar", 1, bl)   ; AC_SRC_OVER, alpha 255, AC_SRC_ALPHA
        DllCall("UpdateLayeredWindow", "Ptr", this.hwnd, "Ptr", screen, "Ptr", pt, "Ptr", sz, "Ptr", mem, "Ptr", src, "UInt", 0, "Ptr", bl, "UInt", 2)
        DllCall("SelectObject", "Ptr", mem, "Ptr", old)
        DllCall("DeleteObject", "Ptr", hbm)
        DllCall("DeleteDC", "Ptr", mem)
        DllCall("ReleaseDC", "Ptr", 0, "Ptr", screen)
        this.UpdateTray()
    }
}
