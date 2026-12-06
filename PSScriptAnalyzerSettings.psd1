@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        # These files are interactive repair scripts. They are not library cmdlets,
        # and prompting through ShouldProcess would hide the script's own prompts.
        'PSUseShouldProcessForStateChangingFunctions'
        # The console window is the user interface of every script.
        'PSAvoidUsingWriteHost'
        # Tests replace built-in commands with stubs so a repair is not started.
        'PSAvoidOverwritingBuiltInCmdlets'
    )
}
