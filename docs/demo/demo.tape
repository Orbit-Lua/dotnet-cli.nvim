# The README GIF: the manager selects the startup project, builds it and runs it;
# the shell then runs the built assembly. Run it through record.lua, which
# supplies the output and the session that the hidden line enters.
# Each Wait+Screen names text that only its beat shows. A beat that fails ends
# the tape with an error, and the recorder publishes nothing.

Set Shell bash
Set FontSize 15
Set LetterSpacing 0
Set FontFamily "FiraCode Nerd Font"
Set Width 1280
Set Height 720
Set Padding 24
Set Theme "TokyoNight"
Set TypingSpeed 60ms
Set WaitPattern /^\$\s*$/
Set WaitTimeout 30s

Hide
Type 'source "$DOTNET_DEMO_ENTER"'
Enter
Wait
Type "clear"
Enter
Wait
Show

# Beat 1: open the project.
Type "nvim Program.cs"
Enter
Wait+Screen /Console\.WriteLine/
Sleep 1s

# Beat 2: open the manager.
Type ":DotnetManager"
Enter
Wait+Screen /Dotnet Manager/
Sleep 1s

# Beat 3: select the startup project.
Down
Sleep 400ms
Enter
Wait+Screen /Workspace Action/
Sleep 1s
Enter
Wait+Screen /Demo\.csproj/
Sleep 1s
Enter
Wait+Screen /Startup project: \/home\/demo\/Demo\/Demo\.csproj/
Sleep 1500ms

# Beat 4: build the Debug configuration.
Escape
Sleep 400ms
Escape
Sleep 400ms
Down
Sleep 400ms
Enter
Wait+Screen /Build Configuration/
Sleep 1s
Enter
Wait+Screen /Build succeeded/
Wait+Screen /Output Build \[Done\]/
Sleep 3s

# Beat 5: run the project. The menu line of Run holds no "$ ", so the first
# wait matches only the echoed command.
Escape
Sleep 400ms
Down
Sleep 400ms
Enter
Wait+Screen /\$ dotnet run --project/
Wait+Screen /Hello from dotnet-cli\.nvim!/
Wait+Screen /Output Main \[Done\]/
Sleep 3s

# Beat 6: the shell runs the assembly of beat 4. Run left the focus in the output
# panel, so the first key only leaves that panel.
Escape
Sleep 400ms
Escape
Sleep 400ms
Type ":q"
Enter
Wait
Type "dotnet bin/Debug/net10.0/Demo.dll"
Enter
Wait+Screen /Demo\.dll\s+Hello from dotnet-cli\.nvim!/
Sleep 3s

Hide
Type "exit"
Enter
Sleep 500ms
