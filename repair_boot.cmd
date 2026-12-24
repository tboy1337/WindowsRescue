@echo off
setlocal EnableExtensions EnableDelayedExpansion
set "ERRORLEVEL="
set /a WR_UN_MAX=999
set /a WR_REBOOT_RC=3010
set WR_ERR_NOSPACE=267
set /a PROMPT_TRY_LIMIT=20
set /a MENU_VISIT_LIMIT=200
set /a MENU_VISITS=0
set "WR_LOG_NAME=repair_boot.cmd"

rem ============================================================================
rem  repair_boot.cmd - Windows Recovery Environment repair helper, version 3.0
rem
rem  Run from Windows RE (Troubleshoot, Advanced options, Command Prompt) or from
rem  Windows installation media (Repair your computer, then Command Prompt).
rem  The script refuses to run inside a normal Windows session.
rem
rem  Operations (each can be run on its own):
rem    1  chkdsk on the Windows volume
rem    2  DISM /RestoreHealth and SFC against the offline Windows image
rem    3  Boot repair with bcdboot (UEFI/GPT or BIOS/MBR, detected from the disk)
rem    4  Schedule Windows Memory Diagnostic for the next boot
rem    5  All of the above in order
rem    6  Advanced boot repair (always replaces the BCD store with a fresh one)
rem    8  Unlock a BitLocker drive and re-detect Windows
rem
rem  Safety rules built into this script:
rem    - No partition is ever deleted or created.
rem    - No partition is formatted; unknown or ambiguous layouts are refused.
rem    - The BCD store is backed up before it is touched and restored if
rem      bcdboot fails.
rem    - Boot repair needs an explicit Y after the target is displayed.
rem
rem  Logs: X:\repair_boot.N\repair_boot.log, copied to
rem        <Windows drive>\repair_boot_logs\run.N when the script exits.
rem ============================================================================

set "SCRIPT_VERSION=3.0"
set "WR_HELP=/?"
if /i "%~1"=="%WR_HELP%" goto usage
if /i "%~1"=="-h" goto usage
if /i "%~1"=="--help" goto usage

rem Never resolve a privileged recovery tool from the offline installation or launch folder.
set "TOOL_DIR=%SystemRoot%\System32"
pushd "%TOOL_DIR%"
if errorlevel 1 exit /b 1
call :recovery_session
set "FINAL_RC=!errorlevel!"
popd
exit /b !FINAL_RC!

rem Run one complete session in the recovery environment's tool directory.
:recovery_session
call :check_winre
if errorlevel 1 (
    echo ERROR: This script must be run from the Windows Recovery Environment or Windows PE.
    echo Start the PC from recovery media, or use Troubleshoot, Advanced options, Command Prompt.
    echo Running it inside a normal Windows session is blocked on purpose.
    exit /b 1
)

set "WORKDIR="
set "SCRATCH="
set "BACKUP_DIR="
call :unique_name "%SystemDrive%\repair_boot" WORKDIR
if errorlevel 1 exit /b 1
md "%WORKDIR%" >nul 2>&1
if errorlevel 1 exit /b 1
set "LOGFILE=%WORKDIR%\repair_boot.log"
set "DP_SCRIPT=%WORKDIR%\dp_script.txt"
set "DP_OUT=%WORKDIR%\dp_out.txt"
set "DRIVES_FILE=%WORKDIR%\drives.txt"
set "SESSION_RC=0"

set "RES_CHKDSK=not run"
set "RES_DISM=not run"
set "RES_SFC=not run"
set "RES_BOOT=not run"
set "RES_MEM=not run"
set "FORCE_FRESH=0"
set "CK_SURFACE=N"
set "WIN_DRIVE="
set "TARGET_WINDIR="
set "FW_MODE=Unknown"
set "DISK_STYLE=Unknown"
set "BOOT_MODE=Unknown"
set "TARGET_DISK="
set "SYS_PART="
set "SYS_VOL="
set "SYS_DRIVE="
set "SYS_MOUNTED="
set "BCD_PATH="
set "DP_USED="
rem  These are assigned by name in helpers (set "%~2=..." in :ask_yn, WIN_n in
rem  :detect_windows, RESULT_VAR_RC in :dism_check). Clearing them here means a
rem  value inherited from the environment can never be mistaken for an answer.
set "ANS_ADV="
set "ANS_REVERT="
set "ANS_BOOT="
set "ANS_MEM="
set "ANS_FORCE="
set "ALL_MEM="
set "WIN_1="
set "ST_CHECK="
set "ST_SCAN="
set "ST_CHECK_RC="
set "ST_SCAN_RC="

>>"%LOGFILE%" echo ================================================================
>>"%LOGFILE%" echo %WR_LOG_NAME% v%SCRIPT_VERSION% session started %DATE% %TIME: =0%

echo ==============================================================
echo   Windows Recovery Environment Repair Script  v%SCRIPT_VERSION%
echo ==============================================================
echo.

call :check_tools
if defined MISSING_REQUIRED (
    echo ERROR: Required tools are missing from this environment: !MISSING_REQUIRED!
    call :info "Missing required tools: !MISSING_REQUIRED!"
    exit /b 1
)

call :ensure_windows
if errorlevel 1 (
    call :cleanup
    exit /b 1
)

call :detect_environment

set /a MENU_VISITS+=1
call :menu_visits_left
if errorlevel 1 goto menu_limit
goto menu

rem ============================================================================
rem  MENU
rem ============================================================================
:menu
cls
echo ==============================================================
echo   Windows Recovery Environment Repair Script  v%SCRIPT_VERSION%
echo ==============================================================
echo   Windows installation : !WIN_DRIVE!
echo   Firmware mode        : !FW_MODE!
echo   Disk partition style : !DISK_STYLE!
echo   Boot repair mode     : !BOOT_MODE!
echo ==============================================================
echo   1  Check and repair the file system     chkdsk
echo   2  Repair system files                  DISM and SFC
echo   3  Repair boot files and BCD            bcdboot
echo   4  Schedule memory diagnostic on next boot
echo   5  Run ALL of the above in order        recommended
echo   6  Advanced boot repair                 always rebuilds a fresh BCD
echo   7  Exit
echo   8  Unlock a BitLocker drive and re-detect Windows
echo ==============================================================
set "MENU_CHOICE="
set /p "MENU_CHOICE=Enter your choice (1-8): "
if not defined MENU_CHOICE goto finish
if "!MENU_CHOICE!"=="1" goto do_chkdsk
if "!MENU_CHOICE!"=="2" goto do_sfcdism
if "!MENU_CHOICE!"=="3" goto do_startup
if "!MENU_CHOICE!"=="4" goto do_memory
if "!MENU_CHOICE!"=="5" goto do_all
if "!MENU_CHOICE!"=="6" goto do_advanced
if "!MENU_CHOICE!"=="7" goto finish
if "!MENU_CHOICE!"=="8" goto do_unlock
echo Invalid choice.
set /a MENU_VISITS+=1
call :menu_visits_left
if errorlevel 1 goto menu_limit
goto menu_pause

:menu_pause
echo.
pause
set /a MENU_VISITS+=1
call :menu_visits_left
if errorlevel 1 goto menu_limit
goto menu

:do_chkdsk
call :ask_surface
call :run_chkdsk
call :record_outcome !errorlevel!
set /a MENU_VISITS+=1
call :menu_visits_left
if errorlevel 1 goto menu_limit
goto menu_pause

:do_sfcdism
call :run_sfcdism
call :record_outcome !errorlevel!
set /a MENU_VISITS+=1
call :menu_visits_left
if errorlevel 1 goto menu_limit
goto menu_pause

:do_startup
set "FORCE_FRESH=0"
call :run_startup
call :record_outcome !errorlevel!
set /a MENU_VISITS+=1
call :menu_visits_left
if errorlevel 1 goto menu_limit
goto menu_pause

:do_memory
call :run_memdiag
call :record_outcome !errorlevel!
set /a MENU_VISITS+=1
call :menu_visits_left
if errorlevel 1 goto menu_limit
goto menu_pause

:do_advanced
echo.
echo ===== ADVANCED BOOT REPAIR =====
echo This replaces the BCD store with a freshly generated one. Boot entries for
echo other operating systems on this PC will be removed from the BCD.
echo The old store is backed up on the selected Windows volume.
set "WR_ARG_1=Continue with advanced boot repair?"
call :ask_yn "!WR_ARG_1!" ANS_ADV N
if /i not "!ANS_ADV!"=="Y" (
    rem Retain the cancellation in the summary even if another menu item runs.
    set "RES_BOOT=cancelled by user"
    call :record_outcome 2
    set /a MENU_VISITS+=1
    call :menu_visits_left
    if errorlevel 1 goto menu_limit
    goto menu_pause
)
set "FORCE_FRESH=1"
call :run_startup
call :record_outcome !errorlevel!
set "FORCE_FRESH=0"
set /a MENU_VISITS+=1
call :menu_visits_left
if errorlevel 1 goto menu_limit
goto menu_pause

:do_unlock
call :unlock_bitlocker
if errorlevel 1 goto menu_pause
call :ensure_windows
if errorlevel 1 goto finish
call :detect_environment
set /a MENU_VISITS+=1
call :menu_visits_left
if errorlevel 1 goto menu_limit
goto menu_pause

:do_all
echo.
echo Running all repairs in order: disk check, system files, boot repair, then
echo an optional memory test. This can take one to several hours on large disks.
call :ask_surface
set "WR_ARG_2=Schedule the memory diagnostic for the next boot at the end?"
call :ask_yn "!WR_ARG_2!" ALL_MEM N
set "FORCE_FRESH=0"
call :run_chkdsk
if errorlevel 1 goto all_stopped
call :run_sfcdism
if errorlevel 1 goto all_stopped
call :run_startup
if errorlevel 1 goto all_stopped
if /i "!ALL_MEM!"=="Y" call :run_memdiag
if errorlevel 1 goto all_stopped
goto finish

:all_stopped
call :record_outcome !errorlevel!
call :info "Remaining repairs stopped."
goto finish

rem Preserve failure over cancellation; a later skipped or successful step cannot mask it.
:record_outcome
if "%~1"=="0" exit /b 0
if "%~1"=="2" (
    if "!SESSION_RC!"=="0" set "SESSION_RC=2"
) else (
    set "SESSION_RC=1"
)
exit /b 0

rem ============================================================================
rem  ENVIRONMENT CHECKS
rem ============================================================================
:check_winre
set "IN_PE="
"%SystemRoot%\System32\reg.exe" query "HKLM\SYSTEM\CurrentControlSet\Control\MiniNT" >nul 2>&1
if not errorlevel 1 set "IN_PE=1"
if not defined IN_PE (
    "%SystemRoot%\System32\reg.exe" query "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\WinPE" >nul 2>&1
    if not errorlevel 1 set "IN_PE=1"
)
if not defined IN_PE exit /b 1
exit /b 0

rem  Resolve tools from the recovery image, not the offline installation or launch folder.
:check_tools
set "MISSING_REQUIRED="
for %%T in (diskpart.exe dism.exe sfc.exe chkdsk.exe bcdboot.exe bcdedit.exe reg.exe findstr.exe attrib.exe fc.exe mountvol.exe) do (
    if not exist "!TOOL_DIR!\%%T" call :note_missing %%T
)
call :locate_bootsect
set "HAVE_MANAGEBDE="
set "HAVE_WPEUTIL="
set "HAVE_FSUTIL="
if exist "%TOOL_DIR%\manage-bde.exe" set "HAVE_MANAGEBDE=1"
if exist "%TOOL_DIR%\wpeutil.exe" set "HAVE_WPEUTIL=1"
if exist "%TOOL_DIR%\fsutil.exe" set "HAVE_FSUTIL=1"
call :log "Optional tools: bootsect=!HAVE_BOOTSECT! manage-bde=!HAVE_MANAGEBDE!"
call :log "Optional tools: wpeutil=!HAVE_WPEUTIL! fsutil=!HAVE_FSUTIL!"
exit /b 0

rem Only accept bootsect from the running recovery image. Never search installation media or PATH.
:locate_bootsect
set "HAVE_BOOTSECT="
for %%T in ("%TOOL_DIR%\bootsect.exe" "%TOOL_DIR%\..\..\sources\bootsect.exe" "%TOOL_DIR%\..\..\boot\bootsect.exe") do (
    if not defined HAVE_BOOTSECT if exist "%%~fT" set "HAVE_BOOTSECT=%%~fT"
)
exit /b 0

rem ---------------------------------------------------------------------------
rem  Find the Windows installation. Returns 0 found, 1 none found, 2 cancelled.
rem ---------------------------------------------------------------------------
:detect_windows
set "WIN_COUNT=0"
set "WIN_DRIVE="
set "TARGET_WINDIR="
echo Detecting Windows installations...
rem  A drive counts as Windows when it holds the SYSTEM hive or ntoskrnl.exe.
rem  The recovery RAM disk is skipped, and the list leaves out X and floppy A and B.
for %%D in (C D E F G H I J K L M N O P Q R S T U V W Y Z) do (
    if /i not "%%D:"=="%SystemDrive%" (
        set "DW_FOUND="
        if exist "%%D:/Windows\System32\config\SYSTEM" set "DW_FOUND=1"
        if exist "%%D:/Windows\System32\ntoskrnl.exe" set "DW_FOUND=1"
        if defined DW_FOUND (
            call :bump_win_count
            set "WIN_!WIN_COUNT!=%%D:"
            call :log "Windows installation candidate: %%D:"
        )
    )
)
if !WIN_COUNT! equ 0 exit /b 1
if !WIN_COUNT! equ 1 (
    set "WIN_DRIVE=!WIN_1!"
    goto detect_windows_done
)
echo.
echo Multiple Windows installations were found:
for /l %%I in (1,1,!WIN_COUNT!) do (
    echo.
    echo   %%I   !WIN_%%I!
    vol !WIN_%%I!
)

set /a DW_TRIES=0

:detect_windows_pick
echo.
set "DW_SEL="
set /p "DW_SEL=Select the installation to repair, 1 to !WIN_COUNT!, or Q to quit: "
if /i "!DW_SEL!"=="Q" exit /b 2
for /l %%I in (1,1,!WIN_COUNT!) do (
    if "!DW_SEL!"=="%%I" call :select_listed_windows %%I
)
if not defined WIN_DRIVE (
    rem The selection was not one of the listed installations.
    echo Invalid selection.
    set /a DW_TRIES+=1
    call :dw_tries_left
    if errorlevel 1 exit /b 2
    goto detect_windows_pick
)

:detect_windows_done
set "TARGET_WINDIR=!WIN_DRIVE!\Windows"
set "WINDOWS_VOLUME_ID="
call :read_windows_identity
if errorlevel 1 (
    call :info "Cannot identify Windows volume !WIN_DRIVE!."
    exit /b 2
)
set "WINDOWS_VOLUME_ID=!FOUND_ID!"
echo Using Windows installation on !WIN_DRIVE!
call :log "Selected Windows installation !WIN_DRIVE!"
exit /b 0

rem  Finds a Windows installation, offering a BitLocker unlock and a rescan when none is
rem  visible. Returns 1 when the user quits.
:ensure_windows
call :detect_windows
if not errorlevel 1 exit /b 0
if errorlevel 2 exit /b 1

set /a EW_TRIES=0

:ensure_windows_none
echo.
echo No Windows installation was found on any visible drive.
echo   - If the drive is protected by BitLocker it must be unlocked first.
echo   - If no disk is visible at all, load the storage driver with drvload.
echo.
echo   U  unlock a BitLocker drive with its recovery pass^
word
echo   R  rescan drives
echo   Q  quit
set "EW_ANS="
set /p "EW_ANS=Choose U, R or Q: "
if not defined EW_ANS exit /b 1
if /i "!EW_ANS!"=="Q" exit /b 1
if /i "!EW_ANS!"=="U" call :unlock_bitlocker
call :detect_windows
if not errorlevel 1 exit /b 0
if errorlevel 2 exit /b 1
set /a EW_TRIES+=1
call :ew_tries_left
if errorlevel 1 exit /b 1
goto ensure_windows_none

rem ---------------------------------------------------------------------------
rem  Firmware mode, partition style of the Windows disk, system partition.
rem  This is read-only. Do not retain a usable mode after incomplete discovery.
rem ---------------------------------------------------------------------------
:detect_environment
if defined SYS_MOUNTED exit /b 1
set "FW_MODE=Unknown"
set "DISK_STYLE=Unknown"
set "BOOT_MODE=Unknown"
set "TARGET_DISK="
set "SYS_PART="
set "DISK_ID="
set "SYS_VOL="
set "SYS_DRIVE="
set "SYS_MOUNTED="
set "BCD_PATH="
echo.
echo Inspecting firmware mode and disk layout. This takes a few seconds...

if defined HAVE_WPEUTIL wpeutil UpdateBootInfo >nul 2>&1
set "FW_RAW="
for /f "tokens=2* delims= " %%A in ('reg query "HKLM\SYSTEM\CurrentControlSet\Control" /v PEFirmwareType 2^>nul ^| findstr /c:"PEFirmwareType"') do set "FW_RAW=%%B"
if "!FW_RAW!"=="0x1" set "FW_MODE=BIOS"
if "!FW_RAW!"=="0x2" set "FW_MODE=UEFI"
set "WR_ARG_3=Firmware mode of this environment: !FW_MODE! raw value !FW_RAW!"
call :info "!WR_ARG_3!"

call :windows_disk
if errorlevel 1 (
    set "WR_ARG_4=WARNING: diskpart could not inspect volume !WIN_DRIVE!"
    call :info "!WR_ARG_4!"
    exit /b 1
)
set "TARGET_DISK=!FOUND_DISK!"
set "WR_ARG_6=Windows volume !WIN_DRIVE! is on disk !TARGET_DISK!"
call :info "!WR_ARG_6!"

call :dp_begin
call :dp_add "select disk !TARGET_DISK!"
call :dp_add "uniqueid disk"
call :dp_add "list partition"
call :dp_run
if errorlevel 1 (
    set "WR_ARG_7=WARNING: diskpart could not inspect disk !TARGET_DISK!"
    call :info "!WR_ARG_7!"
    exit /b 1
)

call :read_disk_id
if errorlevel 1 exit /b 1
set "DISK_ID=!FOUND_ID!"
set "DISK_STYLE=GPT"
if "!DISK_ID:~8!"=="" set "DISK_STYLE=MBR"
copy /y "%DP_OUT%" "%WORKDIR%\partitions.txt" >nul
if errorlevel 1 exit /b 1
set "LAYOUT_ERROR="
for /f "tokens=2,3 delims=* " %%A in ('findstr /r /c:"^[ *]*Partition [0-9][0-9]* " "%WORKDIR%\partitions.txt"') do (
    set "CANDIDATE=%%A"
    set "PART_KIND=%%B"
    call :inspect_candidate
    if errorlevel 1 set "LAYOUT_ERROR=1"
)
if defined LAYOUT_ERROR exit /b 1
if not defined SYS_PART exit /b 1
if "!DISK_STYLE!"=="GPT" set "BOOT_MODE=UEFI"
if "!DISK_STYLE!"=="MBR" set "BOOT_MODE=BIOS"
set "TARGET_DESC=!BOOT_MODE! disk !TARGET_DISK! partition !SYS_PART! volume !SYS_VOL!"
call :info "Verified target: !TARGET_DESC!"
exit /b 0

rem Keep drive-letter reuse from redirecting operations to a newly attached volume.
:read_windows_identity
set "FOUND_ID="
"%SystemRoot%\System32\mountvol.exe" !WIN_DRIVE!\ /L > "%WORKDIR%\windows_volume.txt" 2>nul
if errorlevel 1 exit /b 1
for /f "tokens=2 delims={}" %%G in ('findstr /i /l /c:"Volume{" "%WORKDIR%\windows_volume.txt"') do (
    if defined FOUND_ID exit /b 1
    set "FOUND_ID=%%G"
)
if not defined FOUND_ID exit /b 1
if "!FOUND_ID:~35,1!"=="" exit /b 1
call :validate_disk_id
exit /b !errorlevel!

rem Reconfirm Windows is still the selected volume before writing or deleting by letter.
:verify_windows_identity
if not defined WINDOWS_VOLUME_ID exit /b 1
call :read_windows_identity
if errorlevel 1 exit /b 1
if /i not "!WINDOWS_VOLUME_ID!"=="!FOUND_ID!" exit /b 1
exit /b 0

rem All volume repairs require one physical disk behind the selected Windows volume.
:windows_disk
call :verify_windows_identity
if errorlevel 1 exit /b 1
call :dp_begin
call :dp_add "select volume !WIN_DRIVE:~0,1!"
call :dp_add "detail volume"
call :dp_run
if errorlevel 1 exit /b 1
call :single_disk
if errorlevel 1 exit /b 1
call :verify_windows_identity
exit /b !errorlevel!

rem Reject spanned volumes, missing rows, and unsupported table formats.
:single_disk
set "FOUND_DISK="
for /f "tokens=2,3 delims=* " %%A in ('findstr /r /c:"^[ *]*Disk [0-9][0-9]* " "%DP_OUT%"') do (
    if defined FOUND_DISK exit /b 1
    if /i not "%%B"=="Online" exit /b 1
    set "FOUND_DISK=%%A"
)
call :is_digits FOUND_DISK
exit /b !errorlevel!

rem Extract only DiskPart's disk ID field, never an arbitrary GUID in its output.
:read_disk_id
set "FOUND_ID="
for /f "tokens=3 delims= " %%A in ('findstr /i /r /c:"^Disk ID: [0-9a-f{][0-9a-f{}-]*$" "%DP_OUT%"') do (
    if defined FOUND_ID exit /b 1
    set "FOUND_ID=%%A"
)
if not defined FOUND_ID exit /b 1
call :validate_disk_id
exit /b !errorlevel!

rem Accept a complete nonzero MBR signature or GUID, and no other disk identifier.
:validate_disk_id
set "ID_HEX=!FOUND_ID!"
if "!ID_HEX:~0,1!"=="{" if "!ID_HEX:~-1!"=="}" set "ID_HEX=!ID_HEX:~1,-1!"
if "!ID_HEX:~8!"=="" (
    rem MBR signatures have exactly eight hex digits.
    if "!ID_HEX:~7!"=="" exit /b 1
) else (
    if not "!ID_HEX:~36!"=="" exit /b 1
    if not "!ID_HEX:~8,1!!ID_HEX:~13,1!!ID_HEX:~18,1!!ID_HEX:~23,1!"=="----" exit /b 1
    set "ID_HEX=!ID_HEX:-=!"
    if "!ID_HEX:~31!"=="" exit /b 1
    if not "!ID_HEX:~32!"=="" exit /b 1
)
set "NONZERO_ID=!ID_HEX:0=!"
if not defined NONZERO_ID exit /b 1
for %%H in (a b c d e f) do call :strip_hex %%H
call :digits_only ID_HEX
exit /b !errorlevel!

rem Replace one hex letter so the remaining characters can be checked as digits.
:strip_hex
set "ID_HEX=!ID_HEX:%~1=0!"
exit /b 0

rem GPT requires an ESP GUID; BIOS requires one active primary NTFS-type partition.
:inspect_candidate
call :is_digits CANDIDATE
if errorlevel 1 exit /b 1
if "!DISK_STYLE!"=="GPT" if /i not "!PART_KIND!"=="System" exit /b 0
call :dp_begin
call :dp_add "select disk !TARGET_DISK!"
call :dp_add "select partition !CANDIDATE!"
call :dp_add "detail partition"
call :dp_run
if errorlevel 1 exit /b 1
if "!DISK_STYLE!"=="GPT" (
    rem The table's System description alone does not establish EFI partition type.
    cmd /c findstr /i /r /c:"^Type *: *c12a7328-f81f-11d2-ba4b-00a0c93ec93b *$" "%DP_OUT%" >nul
    if errorlevel 1 exit /b 1
) else (
    cmd /c findstr /i /r /c:"^Active *: *No *$" "%DP_OUT%" >nul
    if not errorlevel 1 exit /b 0
    cmd /c findstr /i /r /c:"^Active *: *Yes *$" "%DP_OUT%" >nul
    if errorlevel 1 exit /b 1
    if /i not "!PART_KIND!"=="Primary" exit /b 1
    cmd /c findstr /i /r /c:"^Type *: *07 *$" "%DP_OUT%" >nul
    if errorlevel 1 exit /b 1
)
if defined SYS_PART exit /b 1
set "SYS_PART=!CANDIDATE!"
call :read_partition_volume
if errorlevel 1 exit /b 1
set "SYS_VOL=!FOUND_VOL!"
set "SYS_DRIVE=!FOUND_DRIVE!"
exit /b 0

rem Parse only fixed, typed columns; never pass a disk label back through CALL.
:read_partition_volume
set "VOL_ROW="
set "ROW_SEEN="
set "FOUND_VOL="
set "FOUND_DRIVE="
cmd /c findstr /r /c:"^[ *]*Volume [0-9][0-9]* " "%DP_OUT%" > "%WORKDIR%\partition_volume.txt"
if errorlevel 1 exit /b 1
for /f "delims=" %%A in ('type "%WORKDIR%\partition_volume.txt"') do (
    if defined ROW_SEEN exit /b 1
    set "ROW_SEEN=1"
)
rem Read bytes as input data; interpolating a FOR variable would expand bangs in labels.
set /p "VOL_ROW="<"%WORKDIR%\partition_volume.txt"
if not defined VOL_ROW exit /b 1
call :volume_fields
call :is_digits FOUND_VOL
if errorlevel 1 exit /b 1
if "!DISK_STYLE!"=="GPT" if /i not "!VOL_FS!"=="FAT32" exit /b 1
if "!DISK_STYLE!"=="MBR" if /i not "!VOL_FS!"=="NTFS " exit /b 1
if "!VOL_LETTER!"==" " exit /b 0
call :is_letter VOL_LETTER
if errorlevel 1 exit /b 1
set "FOUND_DRIVE=!VOL_LETTER!:"

exit /b 0

rem Extract fields from DiskPart's English volume table.
:volume_fields
for /f "tokens=2 delims=* " %%V in ("!VOL_ROW:~0,14!") do set "FOUND_VOL=%%V"
set "VOL_LETTER=!VOL_ROW:~15,1!"
set "VOL_FS=!VOL_ROW:~32,5!"
exit /b 0

rem ============================================================================
rem  LOGGING AND PROMPT HELPERS
rem ============================================================================
:log
>>"%LOGFILE%" echo [%TIME: =0%] %~1
exit /b 0

rem  call :info "message"   - prints a message and appends it to the log
:info
echo.%~1
>>"%LOGFILE%" echo [%TIME: =0%] %~1
exit /b 0

rem  call :ask_yn "prompt" RESULT_VAR DEFAULT   - RESULT_VAR becomes Y or N
:ask_yn
set "%~2="
set "YN_ANS="
set /p "YN_ANS=%~1 [Y/N, default %~3]: "
if not defined YN_ANS set "YN_ANS=%~3"
if /i "!YN_ANS!"=="Y" (
    set "%~2=Y"
) else (
    set "%~2=N"
)
call :log "Prompt answered %~2=!%~2! for: %~1"
exit /b 0

rem  call :digits_only VARNAME   - returns 0 if the variable is non-empty and
rem  holds only the characters 0 to 9. Digits are removed by string substitution
rem  because FOR /F skips any line that starts with its eol character (default
rem  a semicolon), which would let a value such as ;abc pass a delims check.
:digits_only
set "DO_REST=!%~1!"
if not defined DO_REST exit /b 1
for %%N in (0 1 2 3 4 5 6 7 8 9) do (
    if defined DO_REST call :strip_digit %%N
)
if defined DO_REST exit /b 1
exit /b 0

rem  call :is_digits VARNAME   - returns 0 if the variable holds 1 to 4 digits
:is_digits
set "ID_VAL=!%~1!"
if not defined ID_VAL exit /b 1
if not "!ID_VAL:~4!"=="" exit /b 1
call :digits_only ID_VAL
exit /b !errorlevel!

rem  call :is_letter VARNAME   - returns 0 if the variable holds one letter A to Z
:is_letter
set "IL_VAL=!%~1!"
set "IL_OK="
if not defined IL_VAL exit /b 1
for %%L in (A B C D E F G H I J K L M N O P Q R S T U V W X Y Z) do if /i "!IL_VAL!"=="%%L" set "IL_OK=1"
if defined IL_OK exit /b 0
exit /b 1

rem  call :unique_name "base" RESULT_VAR   - RESULT_VAR becomes base.N, unused
:unique_name
set "%~2="
set "UN_N=0"

:unique_name_loop
set /a UN_N+=1
if !UN_N! gtr !WR_UN_MAX! exit /b 1
if exist "%~1.!UN_N!" goto unique_name_loop
set "%~2=%~1.!UN_N!"
exit /b 0

rem  call :wait_secs N   - sleeps about N seconds using ping, harmless if absent
:wait_secs
set /a WS_COUNT=%~1+1
ping -n !WS_COUNT! 127.0.0.1 >nul 2>&1
exit /b 0

rem  Asks whether chkdsk should run a full surface scan. The answer is stored in CK_SURFACE.
:ask_surface
set "WR_ARG_9=Include a full surface scan, chkdsk /r? It can take hours on large disks"
call :ask_yn "!WR_ARG_9!" CK_SURFACE N
exit /b 0

rem ============================================================================
rem  DISKPART HELPERS
rem  diskpart.exe documents exit code 0 as success and 1 to 5 as failures, and it
rem  stops a script at the first failing command. Consecutive diskpart runs can
rem  fail when started too quickly, so runs are spaced out. Never replay a write.
rem ============================================================================
:dp_begin
set "DP_BAD="
type nul > "%DP_SCRIPT%"
if errorlevel 1 set "DP_BAD=1"
exit /b 0

rem  Appends one line to the diskpart script.
:dp_add
>>"%DP_SCRIPT%" echo.%~1
if errorlevel 1 set "DP_BAD=1"
exit /b 0

rem  Run only a completely written script and preserve DiskPart's exit code.
:dp_run
if defined DP_BAD exit /b 1
if defined DP_USED call :wait_secs 15
set "DP_USED=1"
diskpart /s "%DP_SCRIPT%" > "%DP_OUT%" 2>&1
set "DP_RC=!errorlevel!"
>>"%LOGFILE%" echo ---- diskpart exit code !DP_RC!, script follows
>>"%LOGFILE%" type "%DP_SCRIPT%"
>>"%LOGFILE%" echo ---- diskpart output follows
>>"%LOGFILE%" type "%DP_OUT%"
exit /b !DP_RC!

rem  Picks a drive letter that is not in use. Result in FREE_LETTER, no colon.
:find_free_letter
set "FREE_LETTER="
if not defined HAVE_FSUTIL exit /b 1
fsutil fsinfo drives > "%DRIVES_FILE%" 2>nul
if errorlevel 1 exit /b 1
call :drive_listed !WIN_DRIVE:~0,1!
if errorlevel 1 exit /b 1
for %%D in (S T U V W R Q P O N M L K J I H G F E) do (
    if not defined FREE_LETTER (
        call :drive_listed %%D
        if errorlevel 1 if not exist "%%D:/" set "FREE_LETTER=%%D"
    )
)
if not defined FREE_LETTER exit /b 1
exit /b 0

rem ============================================================================
rem  SYSTEM PARTITION (EFI system partition or BIOS active partition)
rem ============================================================================
rem  Sets SYS_DRIVE and BCD_PATH. Returns 0 on success.
:mount_system_partition
set "EXPECTED=!DISK_ID!/!TARGET_DISK!/!SYS_PART!/!SYS_VOL!/!SYS_DRIVE!/!BOOT_MODE!"
call :detect_environment
if errorlevel 1 exit /b 1
if not "!EXPECTED!"=="!DISK_ID!/!TARGET_DISK!/!SYS_PART!/!SYS_VOL!/!SYS_DRIVE!/!BOOT_MODE!" exit /b 1
if not "!FW_MODE!"=="!BOOT_MODE!" exit /b 1
if defined SYS_DRIVE goto mount_verified
call :find_free_letter
if errorlevel 1 exit /b 1
call :dp_begin
call :dp_add "select disk !TARGET_DISK!"
call :dp_add "select partition !SYS_PART!"
call :dp_add "assign letter=!FREE_LETTER!"
call :dp_run
if errorlevel 1 (
    call :info "Assignment failed; inspect !FREE_LETTER!: manually."
    exit /b 1
)
set "SYS_DRIVE=!FREE_LETTER!:"
set "SYS_MOUNTED=1"

:mount_verified
call :verify_targets
if errorlevel 1 exit /b 1
set "BCD_PATH=!SYS_DRIVE!\Boot\BCD"
if "!BOOT_MODE!"=="UEFI" set "BCD_PATH=!SYS_DRIVE!\EFI\Microsoft\Boot\BCD"
exit /b 0

rem Check the disk signature, partition, volume number and actual letter together.
:verify_mapping
call :dp_begin
call :dp_add "select disk !TARGET_DISK!"
call :dp_add "uniqueid disk"
call :dp_add "select partition !SYS_PART!"
call :dp_add "detail partition"
call :dp_run
if errorlevel 1 exit /b 1
call :read_disk_id
if errorlevel 1 exit /b 1
if /i not "!FOUND_ID!"=="!DISK_ID!" exit /b 1
call :read_partition_volume
if errorlevel 1 exit /b 1
if not "!FOUND_VOL!"=="!SYS_VOL!" exit /b 1
if /i not "!FOUND_DRIVE!"=="!SYS_DRIVE!" exit /b 1
exit /b 0

rem Reconfirm both ends of a boot repair after long-running tools or before rollback.
:verify_targets
call :verify_mapping
if errorlevel 1 exit /b 1
call :verify_windows_identity
exit /b !errorlevel!

rem  Removes the drive letter this script assigned to the system partition. Never touches a
rem  letter it did not assign.
:unmount_system_partition
if not defined SYS_MOUNTED exit /b 0
call :verify_mapping
if errorlevel 1 goto unmount_failed
call :dp_begin
call :dp_add "select disk !TARGET_DISK!"
call :dp_add "select partition !SYS_PART!"
call :dp_add "remove letter=!SYS_DRIVE:~0,1!"
call :dp_run
if errorlevel 1 goto unmount_failed
set "WR_ARG_20=Unmounted !SYS_DRIVE!, diskpart exit code !DP_RC!"
call :log "!WR_ARG_20!"
set "SYS_MOUNTED="
set "SYS_DRIVE="
set "BCD_PATH="
exit /b 0

:unmount_failed
call :info "Unmount failed: !SYS_DRIVE!, !TARGET_DESC!."
exit /b 1

rem ============================================================================
rem  BITLOCKER
rem ============================================================================
:unlock_bitlocker
if not defined HAVE_MANAGEBDE (
    echo manage-bde.exe is not available in this environment.
    exit /b 1
)
echo.
echo BitLocker status of all volumes:
manage-bde -status
echo.
set "UB_IN="
set /p "UB_IN=Drive letter to unlock, for example D: "
if not defined UB_IN exit /b 1
set "UB_LETTER=!UB_IN:~0,1!"
if /i not "!UB_IN!"=="!UB_LETTER!" if /i not "!UB_IN!"=="!UB_LETTER!:" exit /b 1
call :is_letter UB_LETTER
if errorlevel 1 (
    echo That is not a valid drive letter.
    exit /b 1
)
echo.
echo Enter the 48 digit recovery pass^
word including the dashes.
echo Note: what you type is visible on screen and is not written to the log.
set "UB_PW="
set /p "UB_PW=Recovery password: "
if not defined UB_PW exit /b 1
set "UB_CHK=!UB_PW:-=!"
if not defined UB_CHK (
    echo The recovery pass^
word is empty.
    exit /b 1
)
call :digits_only UB_CHK
rem The recovery password may contain digits and dashes only.
if errorlevel 1 (
    echo The recovery pass^
word may contain digits and dashes only.
    set "UB_PW="
    set "UB_CHK="
    exit /b 1
)
if not "!UB_CHK:~48!"=="" (
    echo The recovery pass^
word is longer than 48 digits.
    set "UB_PW="
    exit /b 1
)
if "!UB_CHK:~47!"=="" (
    echo The recovery pass^
word is shorter than 48 digits.
    set "UB_PW="
    exit /b 1
)
manage-bde -unlock !UB_LETTER!: -recoverypassword "!UB_PW!"
set "UB_RC=!errorlevel!"
set "UB_PW="
set "UB_CHK="
set "WR_ARG_21=manage-bde unlock of !UB_LETTER!: finished with exit code !UB_RC!"
call :log "!WR_ARG_21!"
if not "!UB_RC!"=="0" (
    echo Unlock failed with exit code !UB_RC!. Check the pass^
word and the drive letter.
    exit /b 1
)
echo Drive !UB_LETTER!: is now unlocked.
exit /b 0

rem ============================================================================
rem  1  CHKDSK
rem  Exit codes from the chkdsk documentation: 0 no errors, 1 errors found and
rem  fixed, 2 cleanup performed, 3 could not check or could not fix.
rem  /r and /x both include /f, so /f is not repeated.
rem ============================================================================
:run_chkdsk
call :windows_disk
if errorlevel 1 (
    set "RES_CHKDSK=aborted, Windows disk not verified"
    call :info "!RES_CHKDSK!"
    exit /b 1
)
echo.
echo ===== DISK CHECK AND REPAIR =====
set "CK_FLAGS=/f /x"
if /i "!CK_SURFACE!"=="Y" set "CK_FLAGS=/r /x"
set "WR_ARG_22=Running chkdsk !WIN_DRIVE! !CK_FLAGS!. This can take a long time."
rem LINT:IGNORE E006
call :info "!WR_ARG_22!"
chkdsk !WIN_DRIVE! !CK_FLAGS!
set "RC=!errorlevel!"
call :interpret_chkdsk !RC! RES_CHKDSK
call :disk_check_ok
exit /b !errorlevel!

rem Only a clean or successfully repaired filesystem can proceed to further writes.
:disk_check_ok
if "!RC!"=="0" exit /b 0
if "!RC!"=="1" exit /b 0
exit /b 1

rem  call :interpret_chkdsk CODE RESULT_VAR
:interpret_chkdsk
set "CK_MSG=chkdsk exit code %~1, the volume could not be checked or fixed"
if "%~1"=="0" set "CK_MSG=OK, no errors found"
if "%~1"=="1" set "CK_MSG=OK, errors were found and fixed"
if "%~1"=="2" set "CK_MSG=cleanup reported, repair not verified"
set "%~2=!CK_MSG!"
call :info "chkdsk result: !CK_MSG!"
exit /b 0

rem ============================================================================
rem  2  DISM AND SFC
rem  The offline image is checked with /CheckHealth and /ScanHealth first. The
rem  DISM reference lists both, with /RestoreHealth, among the /Cleanup-Image
rem  options available for an offline image, and Repair-WindowsImage documents
rem  them with -Path. /RestoreHealth only runs when a check reports corruption.
rem  The image is reported healthy only when BOTH checks complete and print the
rem  English text "No component store corruption detected". Any other result,
rem  including a localized recovery environment, is never reported as healthy:
rem  it either triggers /RestoreHealth or is reported as not verified.
rem  Offline, /RestoreHealth needs a repair source in most cases because Windows
rem  Update is not reachable from the recovery environment.
rem ============================================================================
:run_sfcdism
echo.
echo ===== SYSTEM FILE REPAIR =====
set "RES_DISM=not run"
set "RES_SFC=not run"
call :windows_disk
if errorlevel 1 (
    set "RES_DISM=aborted, Windows disk not verified"
    call :info "!RES_DISM!"
    exit /b 1
)
set "IMAGE_RC=0"
call :unique_name "!WIN_DRIVE!\_repair_boot_scratch" SCRATCH
if errorlevel 1 goto scratch_failed
md "!SCRATCH!" >nul 2>&1
if errorlevel 1 goto scratch_failed
set "SCRATCH_ARG=/scratchdir:!SCRATCH!"
set "DISM_LOG=%WORKDIR%\dism.log"
call :info "DISM log: !DISM_LOG!"
set "WR_ARG_23=Starting DISM and SFC for !WIN_DRIVE!. This can take 20 to 60 minutes."
call :info "!WR_ARG_23!"

rem A pending servicing operation can make SFC and DISM fail until it is cleared.
if exist "!TARGET_WINDIR!\WinSxS\pending.xml" (
    echo.
    echo WARNING: A servicing operation is pending on this Windows installation.
    echo SFC and DISM can fail until it is cleared. Microsoft documents reverting
    echo pending actions only for recovering a Windows image that did not boot.
    set "WR_ARG_24=Revert pending servicing actions now?"
    call :ask_yn "!WR_ARG_24!" ANS_REVERT N
    if /i "!ANS_REVERT!"=="Y" (
        call :verify_image_target
        if errorlevel 1 goto scratch_cleanup
        dism /image:!WIN_DRIVE!\ /cleanup-image /revertpendingactions !SCRATCH_ARG! /logpath:!DISM_LOG!
        set "RC=!errorlevel!"
        set "RES_DISM=revert pending actions exit code !RC!, restart and reassess before continuing"
        call :info "!RES_DISM!"
        set "IMAGE_RC=1"
        goto scratch_cleanup
    )
)

set "ST_CHECK="
set "ST_SCAN="
call :dism_check checkhealth ST_CHECK
if not "!IMAGE_RC!"=="0" goto scratch_cleanup
call :dism_check scanhealth ST_SCAN
if not "!IMAGE_RC!"=="0" goto scratch_cleanup
if "!ST_CHECK!"=="IRREPARABLE" goto image_irreparable
if "!ST_SCAN!"=="IRREPARABLE" goto image_irreparable

set "DO_RESTORE="
set "ALL_HEALTHY="
if "!ST_CHECK!"=="CORRUPT" set "DO_RESTORE=1"
if "!ST_SCAN!"=="CORRUPT" set "DO_RESTORE=1"
if "!ST_CHECK!"=="HEALTHY" if "!ST_SCAN!"=="HEALTHY" set "ALL_HEALTHY=1"
call :info "DISM check results: CheckHealth=!ST_CHECK! ScanHealth=!ST_SCAN!"

rem Only recognized output from both checks is sufficient to skip RestoreHealth.
if defined DO_RESTORE (
    echo.
    echo DISM reported component store problems. Running RestoreHealth.
    call :dism_restore
) else if defined ALL_HEALTHY (
    set "RES_DISM=OK, CheckHealth and ScanHealth found no component store corruption"
    echo.
    echo DISM found no component store corruption. RestoreHealth is not needed.
) else (
    call :dism_unverified
)
if not "!IMAGE_RC!"=="0" goto scratch_cleanup

echo.
call :info "Running SFC offline against !WIN_DRIVE!"
call :verify_image_target
if errorlevel 1 goto scratch_cleanup
sfc /scannow /offbootdir=!WIN_DRIVE!\ /offwindir=!TARGET_WINDIR!
set "RC=!errorlevel!"
if not "!RC!"=="0" set "IMAGE_RC=1"
call :info "SFC exit code !RC!"
set "RES_SFC=finished, exit code !RC!, details in sfcdetails.txt"
if exist "!TARGET_WINDIR!\Logs\CBS\CBS.log" (
    cmd /c findstr /c:"[SR]" "!TARGET_WINDIR!\Logs\CBS\CBS.log" > "%WORKDIR%\sfcdetails.txt" 2>nul
    set "WR_ARG_25=SFC detail lines saved to %WORKDIR%\sfcdetails.txt"
    call :info "!WR_ARG_25!"
)
goto scratch_cleanup

:image_irreparable
set "RES_DISM=failed, component store is not repairable"
call :info "!RES_DISM!"
set "IMAGE_RC=1"

:scratch_cleanup
call :verify_windows_identity
if errorlevel 1 (
    call :info "Target changed. Scratch retained: !SCRATCH!"
    exit /b 1
)
rem LINT:IGNORE SEC003 private scratch directory created by this script; retained when the target identity changed
rd /s /q "!SCRATCH!" >nul 2>&1
if exist "!SCRATCH!\" (
    call :info "Scratch cleanup failed: !SCRATCH!"
    set "IMAGE_RC=1"
)
exit /b !IMAGE_RC!

:scratch_failed
set "RES_DISM=failed to create a private scratch directory"
call :info "!RES_DISM!"
exit /b 1

rem  call :dism_check checkhealth|scanhealth RESULT_VAR
rem  RESULT_VAR becomes HEALTHY, CORRUPT or FAILED, and RESULT_VAR_RC holds the
rem  DISM exit code. The exit code DISM uses for a repairable store is not
rem  documented, so the output text is checked first: "is repairable" means
rem  CORRUPT. "Not repairable" is terminal. Otherwise only exit code 0 plus
rem  "No component store corruption detected" means HEALTHY. Output goes
rem  to a file because DISM draws a progress bar, so these checks print nothing
rem  until they finish. A pending reboot can make DISM report repairable even
rem  when nothing is wrong, which is why pending actions are offered first.
:dism_check
call :verify_image_target
if errorlevel 1 exit /b 1
set "DC_OUT=%WORKDIR%\dism_%~1.txt"
set "DC_STATE=FAILED"
echo.
set "WR_ARG_26=Running DISM /%~1 against !WIN_DRIVE!. This can take several minutes and shows no"
set "WR_ARG_26=%WR_ARG_26% progress."
call :info "!WR_ARG_26!"
dism /image:!WIN_DRIVE!\ /cleanup-image /%~1 !SCRATCH_ARG! /logpath:!DISM_LOG! > "!DC_OUT!" 2>&1
set "DC_RC=!errorlevel!"
>>"%LOGFILE%" type "!DC_OUT!"
cmd /c findstr /v /b /c:"[" "!DC_OUT!"
call :info "DISM /%~1 exit code !DC_RC!"
cmd /c findstr /c:"component store is repairable" "!DC_OUT!" >nul 2>&1
if not errorlevel 1 set "DC_STATE=CORRUPT"
cmd /c findstr /c:"component store is not repairable" /c:"component store cannot be repaired" "!DC_OUT!" >nul 2>&1
if not errorlevel 1 set "DC_STATE=IRREPARABLE"
if "!DC_STATE!"=="FAILED" if "!DC_RC!"=="0" (
    cmd /c findstr /c:"No component store corruption detected" "!DC_OUT!" >nul 2>&1
    if not errorlevel 1 set "DC_STATE=HEALTHY"
)
set "%~2=!DC_STATE!"
set "%~2_RC=!DC_RC!"
exit /b 0

rem  Runs /RestoreHealth with an optional repair source and sets RES_DISM.
:dism_restore
call :find_dism_source
call :verify_image_target
if errorlevel 1 exit /b 1
call :restore_image
exit /b !errorlevel!

rem Recheck the selected Windows volume after prompts and lengthy servicing operations.
:verify_image_target
call :verify_windows_identity
if not errorlevel 1 exit /b 0
set "RES_DISM=aborted, Windows volume identity changed or could not be verified"
call :info "!RES_DISM!"
set "IMAGE_RC=1"
exit /b 1

rem Run the native restore only after source selection and target verification.
:restore_image
call :info "Running DISM RestoreHealth against !WIN_DRIVE!"
dism /image:!WIN_DRIVE!\ /cleanup-image /restorehealth !SRC_ARG! !SCRATCH_ARG! /logpath:!DISM_LOG!
set "RC=!errorlevel!"
call :info "DISM RestoreHealth exit code !RC!"
rem Record whether RestoreHealth finished, asked for a restart, or failed.
if "!RC!"=="0" (
    set "RES_DISM=OK, RestoreHealth completed"
) else if "!RC!"=="!WR_REBOOT_RC!" (
    set "RES_DISM=OK, RestoreHealth completed, restart required"
    set "IMAGE_RC=1"
) else (
    set "RES_DISM=FAILED, RestoreHealth exit code !RC!"
    set "IMAGE_RC=1"
    call :dism_hints
)
exit /b 0

rem  Neither check reported corruption, but at least one did not report healthy.
:dism_unverified
echo.
echo DISM could not verify the component store. A check either failed to run or
echo printed text this script does not recognize, for example on a localized
echo recovery environment.
echo   CheckHealth: !ST_CHECK!, exit code !ST_CHECK_RC!
echo   ScanHealth : !ST_SCAN!, exit code !ST_SCAN_RC!
call :dism_hints
call :ask_yn "Run RestoreHealth anyway?" ANS_FORCE N
if /i "!ANS_FORCE!"=="Y" (
    call :dism_restore
) else (
    set "RES_DISM=NOT VERIFIED, the health checks did not complete, nothing was repaired"
    set "IMAGE_RC=1"
)
exit /b 0

rem  Prints the usual causes of a DISM failure.
:dism_hints
echo.
echo DISM did not complete. Common causes:
echo   - 0x800f081f or 0x800f0950: no repair source. Provide Windows media of the
echo     same build and edition, then run this step again.
echo   - Error 50, 87 or a version message: this recovery environment is older than
echo     the installed Windows. Boot from current installation media instead.
echo   - Error %WR_ERR_NOSPACE% or scratch errors: not enough free space on the Windows drive.
echo   - A pending servicing operation: run this step again and revert pending actions.
echo   Full DISM log: !DISM_LOG!
exit /b 0

rem  Looks for install.wim or install.esd on other drives and builds SRC_ARG.
:find_dism_source
set "SRC_ARG="
set /a FS_TRIES=0

:find_dism_source_scan
set "SRC_FILE="
set "SRC_KIND="
for %%D in (C D E F G H I J K L M N O P Q R S T U V W Y Z) do (
    if not defined SRC_FILE call :try_dism_media %%D
)
if defined SRC_FILE goto find_dism_source_found
echo.
echo No Windows installation media was found to use as a DISM repair source.
echo Attach a Windows installation USB or disc of the same version, then press R to
echo rescan, or press Enter to continue without a source.
set "FS_ANS="
set /p "FS_ANS=R to rescan, Enter to continue: "
if /i "!FS_ANS!"=="R" (
    rem Rescan installation media, and stop after too many passes.
    set /a FS_TRIES+=1
    call :fs_tries_left
    if not errorlevel 1 goto find_dism_source_scan
    echo Stopped rescanning for installation media.
)
set "WR_ARG_27=DISM will run without an explicit repair source"
call :info "!WR_ARG_27!"
exit /b 0

:find_dism_source_found
echo.
echo Repair source candidate: !SRC_FILE!
dism /get-wiminfo /wimfile:!SRC_FILE!
echo.
echo The index must match the edition installed on !WIN_DRIVE!, for example Home or Pro.
set "SRC_IDX="
set /p "SRC_IDX=Image index to use as the repair source, or Enter to skip: "
if not defined SRC_IDX (
    call :info "No repair source index chosen"
    exit /b 0
)
call :is_digits SRC_IDX
if errorlevel 1 (
    set "WR_ARG_28=Invalid index entered, continuing without a repair source"
    call :info "!WR_ARG_28!"
    exit /b 0
)
set "SRC_ARG=/source:!SRC_KIND!:!SRC_FILE!:!SRC_IDX! /limitaccess"
set "WR_ARG_29=Repair source: !SRC_KIND! !SRC_FILE! index !SRC_IDX!"
call :info "!WR_ARG_29!"
exit /b 0

rem ============================================================================
rem  3 and 6  BOOT REPAIR
rem ============================================================================
:run_startup
call :startup_operation
set "OP_RC=!errorlevel!"
call :unmount_system_partition
if errorlevel 1 exit /b 1
exit /b !OP_RC!

rem Run one targeted repair; the caller owns cleanup for every exit path.
:startup_operation
echo.
echo ===== BOOT REPAIR =====
set "RES_BOOT=not run"
set "WR_ARG_30=Boot repair started, fresh BCD forced: !FORCE_FRESH!"
call :info "!WR_ARG_30!"

call :resolve_boot_mode
if errorlevel 1 (
    set "RES_BOOT=skipped, boot mode could not be determined"
    exit /b 1
)
if "!BOOT_MODE!"=="BIOS" if not defined HAVE_BOOTSECT (
    set "RES_BOOT=skipped, trusted bootsect.exe is missing from this recovery image"
    call :info "!RES_BOOT!"
    exit /b 1
)
echo.
echo   Windows installation : !WIN_DRIVE!
echo   Boot mode            : !BOOT_MODE!
echo   Boot target          : disk !TARGET_DISK! ID !DISK_ID! partition !SYS_PART! volume !SYS_VOL! !SYS_DRIVE!
if "!FORCE_FRESH!"=="1" (
    echo   BCD handling         : replace with a freshly generated store
) else (
    echo   BCD handling         : keep a valid store, replace it only if it is damaged or missing
)
echo   A backup copy of the BCD is made first and restored if the rebuild fails.
if /i "!BOOT_MODE!"=="UEFI" echo   The selected ESP is updated; firmware NVRAM entries are not created.
if /i "!BOOT_MODE!"=="BIOS" (
    echo   The MBR boot code and the volume boot sector will be rewritten. This
    echo   replaces any other boot loader installed in the MBR, such as GRUB.
)
echo.
set "WR_ARG_31=Proceed with boot repair on this disk?"
call :ask_yn "!WR_ARG_31!" ANS_BOOT N
if /i not "!ANS_BOOT!"=="Y" (
    set "RES_BOOT=cancelled by user"
    exit /b 2
)

call :mount_system_partition
if errorlevel 1 (
    set "RES_BOOT=aborted, boot target changed or could not be verified"
    exit /b 1
)

call :bcd_backup
if errorlevel 1 (
    set "RES_BOOT=aborted, the BCD backup failed"
    exit /b 1
)
call :check_boot_partition
if errorlevel 1 (
    set "RES_BOOT=aborted, boot partition check did not establish a repaired filesystem"
    exit /b 1
)
call :verify_targets
if errorlevel 1 (
    set "RES_BOOT=aborted, boot target changed during filesystem check"
    exit /b 1
)
call :rebuild_bcd
if errorlevel 1 (
    set "RES_BOOT=failed, bcdboot could not rebuild the boot files"
    exit /b 1
)
call :verify_boot
if errorlevel 1 (
    set "RES_BOOT=failed, new BCD did not pass verification"
    call :restore_bcd
    exit /b 1
)
call :write_boot_code
if errorlevel 1 (
    set "RES_BOOT=partial, BCD verified but the BIOS boot code was not verified"
    exit /b 1
)
set "RES_BOOT=OK, boot files rebuilt on !SYS_DRIVE! for !BOOT_MODE! boot"
call :info "Boot repair finished: !RES_BOOT!"
echo.
echo NOTE: If BitLocker is on, the next start may ask for the recovery key because
echo the boot files changed. Have the key ready.
exit /b 0

rem  Reinspect rather than using cached disk/volume numbers from a prior menu operation.
:resolve_boot_mode
call :detect_environment
if errorlevel 1 (
    call :info "Boot target not verified."
    exit /b 1
)
if /i "!FW_MODE!"=="!BOOT_MODE!" exit /b 0
call :info "Firmware mismatch: required=!BOOT_MODE! current=!FW_MODE!"
exit /b 1

rem  Reserve a persistent backup directory, then copy and compare the store byte-for-byte.
:bcd_backup
call :verify_windows_identity
if errorlevel 1 exit /b 1
set "BCD_BACKUP="
set "BCD_WAS_ABSENT="
if exist "!BCD_PATH!\" exit /b 1
if not exist "!BCD_PATH!" (
    set "BCD_WAS_ABSENT=1"
    set "WR_ARG_34=No existing BCD at !BCD_PATH!, nothing to back up"
    call :info "!WR_ARG_34!"
    exit /b 0
)
call :unique_name "!WIN_DRIVE!\repair_boot_bcd" BACKUP_DIR
if errorlevel 1 (
    set "BCD_BACKUP="
    set "WR_ARG_35=ERROR: no free backup file name for the BCD"
    call :info "!WR_ARG_35!"
    exit /b 1
)
md "!BACKUP_DIR!" >nul 2>&1
if errorlevel 1 exit /b 1
set "BCD_BACKUP=!BACKUP_DIR!\BCD"
copy /b "!BCD_PATH!" "!BCD_BACKUP!" >nul 2>&1
if errorlevel 1 (
    set "WR_ARG_36=ERROR: could not back up the BCD to !BCD_BACKUP!"
    call :info "!WR_ARG_36!"
    exit /b 1
)
fc /b "!BCD_PATH!" "!BCD_BACKUP!" >nul 2>&1
if errorlevel 1 exit /b 1
call :info "Verified BCD backup: !BCD_BACKUP!"
exit /b 0

rem  Never reformat an ESP or continue after an uncertain filesystem check.
:check_boot_partition
if /i "!SYS_DRIVE!"=="!WIN_DRIVE!" exit /b 0
set "WR_ARG_37=Running chkdsk on the boot partition !SYS_DRIVE!"
call :info "!WR_ARG_37!"
chkdsk !SYS_DRIVE! /f
set "RC=!errorlevel!"
call :interpret_chkdsk !RC! RES_CHKDSK_BOOT
call :disk_check_ok
exit /b !errorlevel!

rem  Rebuilds boot files with bcdboot. The BCD is replaced only when forced, missing or
rem  unreadable, and restored from the backup when bcdboot fails.
:rebuild_bcd
set "NEED_FRESH="
set "BCD_MOVED="
if defined BCD_WAS_ABSENT if exist "!BCD_PATH!" (
    rem CHKDSK recovered a store that did not exist when the first backup ran.
    call :bcd_backup
    if errorlevel 1 exit /b 1
)
if "!FORCE_FRESH!"=="1" set "NEED_FRESH=1"
if not exist "!BCD_PATH!" set "NEED_FRESH=1"
rem A readable BCD store can be kept. An unreadable one is replaced.
if exist "!BCD_PATH!" (
    bcdedit /store "!BCD_PATH!" /enum {bootmgr} >nul 2>&1
    if errorlevel 1 (
        set "WR_ARG_42=The existing BCD store is not readable and will be replaced"
        call :info "!WR_ARG_42!"
        set "NEED_FRESH=1"
    )
)
rem Move the old BCD aside before bcdboot writes a new store.
if defined NEED_FRESH if exist "!BCD_PATH!" (
    call :unique_name "!BCD_PATH!.replaced" BCD_MOVED
    if errorlevel 1 exit /b 1
    attrib -s -h -r "!BCD_PATH!" >nul 2>&1
    for %%F in ("!BCD_MOVED!") do (
        call :rename_bcd_file "%%~nxF"
    )
    if exist "!BCD_PATH!" (
        set "WR_ARG_43=ERROR: could not move the old BCD aside"
        call :info "!WR_ARG_43!"
        set "BCD_MOVED="
        exit /b 1
    )
    call :info "Old BCD moved to !BCD_MOVED!"
)

set "BB_FW=UEFI"
if /i "!BOOT_MODE!"=="BIOS" set "BB_FW=BIOS"
set "WR_ARG_44=Running bcdboot !TARGET_WINDIR! /s !SYS_DRIVE! /f !BB_FW!"
call :info "!WR_ARG_44!"
bcdboot "!TARGET_WINDIR!" /s !SYS_DRIVE! /f !BB_FW! /v
set "RC=!errorlevel!"
call :info "bcdboot exit code !RC!"
set "BB_OK="
if "!BB_FW!"=="UEFI" if exist "!SYS_DRIVE!\EFI\Microsoft\Boot\bootmgfw.efi" if exist "!BCD_PATH!" set "BB_OK=1"
if "!BB_FW!"=="BIOS" if exist "!SYS_DRIVE!\bootmgr" if exist "!BCD_PATH!" set "BB_OK=1"
if "!RC!"=="0" if defined BB_OK exit /b 0

set "WR_ARG_45=ERROR: bcdboot did not complete successfully"
call :info "!WR_ARG_45!"
call :restore_bcd
exit /b 1

rem Restore from a verified independent copy, and leave the backup intact.
:restore_bcd
call :verify_targets
if errorlevel 1 (
    call :info "Rollback target changed; backup retained."
    exit /b 1
)
if defined BCD_WAS_ABSENT goto preserve_partial_bcd
if not defined BCD_BACKUP exit /b 1
if not exist "!BCD_BACKUP!" exit /b 1
if exist "!BCD_PATH!" attrib -s -h -r "!BCD_PATH!" >nul 2>&1
copy /b /y "!BCD_BACKUP!" "!BCD_PATH!" >nul 2>&1
if errorlevel 1 (
    set "WR_ARG_46=ERROR: the BCD could not be restored automatically, copy !BCD_BACKUP! over"
    set "WR_ARG_46=!WR_ARG_46! !BCD_PATH! by hand"
    call :info "!WR_ARG_46!"
    exit /b 1
)
fc /b "!BCD_BACKUP!" "!BCD_PATH!" >nul 2>&1
if errorlevel 1 (
    call :info "Restore verification failed. Preserve !BCD_BACKUP!."
    exit /b 1
)
attrib +s +h "!BCD_PATH!" >nul 2>&1
set "WR_ARG_47=The previous BCD store was restored from !BCD_BACKUP!"
call :info "!WR_ARG_47!"
exit /b 0

:preserve_partial_bcd
if not exist "!BCD_PATH!" exit /b 0
call :unique_name "!BCD_PATH!.failed" BCD_MOVED
if errorlevel 1 goto partial_bcd_failed
attrib -s -h -r "!BCD_PATH!" >nul 2>&1
for %%F in ("!BCD_MOVED!") do call :rename_bcd_file "%%~nxF"
if exist "!BCD_PATH!" goto partial_bcd_failed
call :info "Incomplete BCD retained: !BCD_MOVED!"
exit /b 0

:partial_bcd_failed
call :info "Incomplete BCD remains: !BCD_PATH!"
exit /b 1

rem BIOS only; bootsect targets the verified volume and its physical disk.
:write_boot_code
if /i not "!BOOT_MODE!"=="BIOS" exit /b 0
call :verify_targets
if errorlevel 1 exit /b 1
rem bootsect is present, so write the volume boot sector and the MBR.
if defined HAVE_BOOTSECT (
    set "WR_ARG_49=Running bootsect /nt60 !SYS_DRIVE! /force /mbr to write the master boot record"
    call :info "!WR_ARG_49!"
    "!HAVE_BOOTSECT!" /nt60 !SYS_DRIVE! /force /mbr
    set "RC2=!errorlevel!"
    set "WR_ARG_50=bootsect exit code !RC2!"
    call :info "!WR_ARG_50!"
    if "!RC2!"=="0" exit /b 0
    exit /b 1
)
set "WR_ARG_52=WARNING: bootsect unavailable, MBR boot code was not written"
call :info "!WR_ARG_52!"
exit /b 1

rem  Lists the Windows loader entries. Returns 1 when the BCD is unreadable or has no winload entry.
:verify_boot
bcdedit /store "!BCD_PATH!" /enum {bootmgr} >nul 2>&1
if errorlevel 1 exit /b 1
bcdedit /store "!BCD_PATH!" /enum osloader > "%WORKDIR%\bcd_osloader.txt" 2>&1
if errorlevel 1 exit /b 1
echo.
echo Windows loader entries now in the BCD:
cmd /c type "%WORKDIR%\bcd_osloader.txt"
>>"%LOGFILE%" type "%WORKDIR%\bcd_osloader.txt"
rem Check the default entry, not a path or text from some other loader.
bcdedit /store "!BCD_PATH!" /enum {default} > "%WORKDIR%\bcd_default.txt" 2>&1
if errorlevel 1 exit /b 1
call :verify_default_loader
exit /b !errorlevel!

rem Both the loader executable and its Windows image must reside on the selected volume.
:verify_default_loader
set "LOADER_EXT=efi"
if "!BOOT_MODE!"=="BIOS" set "LOADER_EXT=exe"
set "LOADER_PATH="
set "LOADER_DEVICE="
set "LOADER_OS="
for /f "tokens=1,2 delims= " %%A in ('type "%WORKDIR%\bcd_default.txt"') do (
    if /i "%%A"=="path" set "LOADER_PATH=%%B"
    if /i "%%A"=="device" set "LOADER_DEVICE=%%B"
    if /i "%%A"=="osdevice" set "LOADER_OS=%%B"
)
if /i not "!LOADER_PATH!"=="\Windows\system32\winload.!LOADER_EXT!" exit /b 1
if /i not "!LOADER_DEVICE!"=="partition=!WIN_DRIVE!" exit /b 1
if /i not "!LOADER_OS!"=="partition=!WIN_DRIVE!" exit /b 1
exit /b 0

rem ============================================================================
rem  4  MEMORY DIAGNOSTIC
rem ============================================================================
:run_memdiag
call :memdiag_operation
set "OP_RC=!errorlevel!"
call :unmount_system_partition
if errorlevel 1 exit /b 1
exit /b !OP_RC!

rem Schedule the offline diagnostic only after confirming the resolved boot target.
:memdiag_operation
echo.
echo ===== MEMORY DIAGNOSTIC =====
set "RES_MEM=not run"
call :resolve_boot_mode
if errorlevel 1 (
    set "RES_MEM=skipped, boot mode could not be determined"
    exit /b 1
)
echo Windows !WIN_DRIVE!, boot disk !TARGET_DISK! ID !DISK_ID!, partition !SYS_PART!, volume !SYS_VOL!.
set "MEM_PROMPT=Schedule the memory diagnostic for the next boot on this target?"
call :ask_yn "!MEM_PROMPT!" ANS_MEM N
if /i not "!ANS_MEM!"=="Y" (
    set "RES_MEM=cancelled by user"
    exit /b 2
)
call :mount_system_partition
if errorlevel 1 (
    set "RES_MEM=skipped, system partition not available"
    exit /b 1
)
if not exist "!BCD_PATH!" (
    set "RES_MEM=skipped, BCD not found at !BCD_PATH!"
    call :info "!RES_MEM!"
    exit /b 1
)
call :check_memdiag_entry
if errorlevel 1 (
    set "RES_MEM=skipped, no memory diagnostic entry in the BCD, run boot repair first"
    call :info "!RES_MEM!"
    exit /b 1
)
call :bcd_backup
if errorlevel 1 (
    set "RES_MEM=aborted, the BCD backup failed"
    exit /b 1
)
call :schedule_memdiag
exit /b !errorlevel!

rem Confirm that the selected offline store contains the diagnostic entry.
:check_memdiag_entry
bcdedit /store "!BCD_PATH!" /enum {memdiag} >nul 2>&1
exit /b !errorlevel!

rem Write and verify the one-time boot sequence only after consent and backup.
:schedule_memdiag
bcdedit /store "!BCD_PATH!" /bootsequence {memdiag}
set "RC=!errorlevel!"
if not "!RC!"=="0" (
    set "RES_MEM=failed, bcdedit exit code !RC!"
    call :info "!RES_MEM!"
    call :restore_bcd
    exit /b 1
)
bcdedit /store "!BCD_PATH!" /enum {bootmgr} > "%WORKDIR%\bcd_bootmgr.txt" 2>&1
if errorlevel 1 goto memdiag_unverified
cmd /c findstr /i /r /c:"^bootsequence  *{memdiag} *$" "%WORKDIR%\bcd_bootmgr.txt" >nul
if errorlevel 1 goto memdiag_unverified
set "RES_MEM=scheduled for the next boot only, results appear in Event Viewer afterwards"
call :info "Memory diagnostic scheduled in !BCD_PATH!"
exit /b 0

:memdiag_unverified
set "RES_MEM=failed, could not verify the one-time boot sequence"
call :info "!RES_MEM!"
call :restore_bcd
exit /b 1

rem Subroutine :note_missing. Appends one required tool name that is not on PATH.
:note_missing
set "MISSING_REQUIRED=!MISSING_REQUIRED! %~1"
exit /b 0

rem Subroutine :bump_win_count. Counts one detected Windows installation.
:bump_win_count
set /a WIN_COUNT+=1
exit /b 0

rem Subroutine :select_listed_windows. Stores the drive letter chosen from the numbered list.
:select_listed_windows
set "WIN_DRIVE=!WIN_%~1!"
exit /b 0

rem Subroutine :strip_digit. Removes one digit character from DO_REST.
:strip_digit
set "DO_REST=!DO_REST:%~1=!"
exit /b 0

rem Subroutine :drive_listed. Returns 1 when the letter is absent from DRIVES_FILE.
:drive_listed
set "WR_MARK= %~1:"
cmd /c findstr /i /c:"!WR_MARK!" "%DRIVES_FILE%" >nul 2>&1
exit /b !errorlevel!

rem Subroutine :rename_bcd_file. Renames the BCD store to the supplied file name.
:rename_bcd_file
ren "!BCD_PATH!" %1
exit /b 0

rem Subroutine :try_dism_media. Records install.wim or install.esd on one drive letter.
:try_dism_media
if /i "%~1:"=="!WIN_DRIVE!" exit /b 0
if /i "%~1:"=="!SystemDrive!" exit /b 0
if exist "%~1:/sources\install.wim" (
    set "SRC_FILE=%~1:/sources\install.wim"
    set "SRC_KIND=wim"
    exit /b 0
)
if exist "%~1:/sources\install.esd" (
    set "SRC_FILE=%~1:/sources\install.esd"
    set "SRC_KIND=esd"
)
exit /b 0

rem Subroutine :dw_tries_left. Returns 1 when the Windows pick list has been rejected too often.
:dw_tries_left
rem Numeric GTR cannot be quoted without turning the comparison into a string compare.
rem LINT:IGNORE W021
if %DW_TRIES% GTR %PROMPT_TRY_LIMIT% (
    echo Too many invalid entries.
    exit /b 1
)
exit /b 0

rem Subroutine :ew_tries_left. Returns 1 when the no-Windows rescan has repeated too often.
:ew_tries_left
rem Numeric GTR cannot be quoted without turning the comparison into a string compare.
rem LINT:IGNORE W021
if %EW_TRIES% GTR %PROMPT_TRY_LIMIT% (
    echo Stopped rescanning because no Windows installation appeared.
    exit /b 1
)
exit /b 0

rem Subroutine :fs_tries_left. Returns 1 when the DISM media rescan has repeated too often.
:fs_tries_left
rem Numeric GTR cannot be quoted without turning the comparison into a string compare.
rem LINT:IGNORE W021
if !FS_TRIES! GTR !PROMPT_TRY_LIMIT! exit /b 1
exit /b 0

rem Subroutine :menu_visits_left. Returns 1 when the menu has been repeated too many times.
:menu_visits_left
rem Numeric GTR cannot be quoted without turning the comparison into a string compare.
rem LINT:IGNORE W021
if !MENU_VISITS! GTR !MENU_VISIT_LIMIT! exit /b 1
exit /b 0

rem ============================================================================
rem  CLEANUP AND LOG COPY
rem ============================================================================
:cleanup
call :unmount_system_partition
if errorlevel 1 set "SESSION_RC=1"
call :save_logs
exit /b 0

rem  Copies the working logs to the Windows drive so they outlive the recovery RAM disk.
:save_logs
set "LOG_SAVED_TO="
if not defined WIN_DRIVE exit /b 0
call :verify_windows_identity
if errorlevel 1 (
    call :info "Log destination unverified."
    set "SESSION_RC=1"
    exit /b 1
)
set "LOG_ROOT=!WIN_DRIVE!\repair_boot_logs"
if not exist "!LOG_ROOT!\" md "!LOG_ROOT!" >nul 2>&1
if not exist "!LOG_ROOT!\" (
    set "WR_ARG_55=WARNING: could not create !LOG_ROOT!, the logs stay on the RAM disk only"
    call :info "!WR_ARG_55!"
    set "SESSION_RC=1"
    exit /b 1
)
set "LOG_RUN="
call :unique_name "!LOG_ROOT!\run" LOG_RUN
if not defined LOG_RUN (
    set "WR_ARG_56=WARNING: no free log folder name under !LOG_ROOT!"
    call :info "!WR_ARG_56!"
    set "SESSION_RC=1"
    exit /b 1
)
md "!LOG_RUN!" >nul 2>&1
if errorlevel 1 (
    set "WR_ARG_57=WARNING: could not create !LOG_RUN!, the logs stay on the RAM disk only"
    call :info "!WR_ARG_57!"
    set "SESSION_RC=1"
    exit /b 1
)
copy /y "%WORKDIR%\*.log" "!LOG_RUN!\" >nul 2>&1
if errorlevel 1 (
    set "WR_ARG_58=WARNING: could not copy the log files to !LOG_RUN!"
    call :info "!WR_ARG_58!"
    set "SESSION_RC=1"
    exit /b 1
)
copy /y "%WORKDIR%\*.txt" "!LOG_RUN!\" >nul 2>&1
if errorlevel 1 (
    call :info "Incomplete diagnostics: !LOG_RUN!"
    set "SESSION_RC=1"
    exit /b 1
)
set "LOG_SAVED_TO=!LOG_RUN!"
exit /b 0

:menu_limit
echo.
echo Stopped after too many menu repeats.
goto finish

rem ============================================================================
rem  EXIT POINTS, reached with goto and never with call
rem ============================================================================
:finish
echo.
echo ==============================================================
echo   Summary of what actually ran
echo ==============================================================
echo   Disk check    : !RES_CHKDSK!
echo   DISM          : !RES_DISM!
echo   SFC           : !RES_SFC!
echo   Boot repair   : !RES_BOOT!
echo   Memory test   : !RES_MEM!
echo.
call :cleanup
if defined LOG_SAVED_TO echo   Logs saved to: !LOG_SAVED_TO!
echo   Working log  : %LOGFILE%
echo.
echo Close this window and choose Continue to start Windows, or type
echo wpeutil reboot to restart now.
exit /b !SESSION_RC!

:usage
echo repair_boot.cmd v3.0 - Windows Recovery Environment repair helper
echo.
echo Usage: run it from Windows RE or Windows PE command prompt, no arguments.
echo   repair_boot.cmd
echo.
echo It offers chkdsk, DISM with SFC, boot file repair with bcdboot, and a
echo memory diagnostic. Selecting a disk or system-file repair starts that workflow.
echo Boot writes require a separate confirmation showing the target disk and partition.
exit /b 0
