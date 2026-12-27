# The tests GIF: the manager runs a program that asks for a name, and the output
# panel sends the answer. The Test Explorer then finds a failed test, an edit
# fixes it, and the tests pass. Run it through record.lua, which supplies the
# output and the session that the hidden line enters.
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

# Beat 1: open the class.
Type "nvim src/Greeter/Greeting.cs"
Enter
Wait+Screen /public static string For/
Sleep 1s

# Beat 2: run the program. The filter matches the description of Run.
Type ":DotnetManager"
Enter
Wait+Screen /Dotnet Manager/
Sleep 800ms
Type "dotnet run"
Sleep 500ms
Enter
Wait+Screen /src\/Greeter\/Greeter\.csproj/
Sleep 800ms
Type "src"
Sleep 400ms
Enter
Wait+Screen /Your name:/
Sleep 1s

# Beat 3: the output panel sends a line to the program.
Ctrl+L
Sleep 300ms
Type "i"
Wait+Screen /stdin>/
Sleep 400ms
Type "Ada"
Sleep 400ms
Enter
Wait+Screen /Hello, Ada!/
Wait+Screen /\[Done\]/
Sleep 2s

# Beat 4: select the test project. Run saved the project of beat 2.
Escape
Sleep 300ms
Escape
Sleep 300ms
Ctrl+U
Type "workspace"
Sleep 300ms
Enter
Wait+Screen /Workspace Action/
Sleep 500ms
Enter
Wait+Screen /tests\/Greeter\.Tests/
Sleep 300ms
Type "tests"
Sleep 400ms
Enter
Wait+Screen /Startup project: \/home\/demo\/Greeter\/tests/
Sleep 800ms

# Beat 5: run all tests. One fails.
Escape
Sleep 200ms
Escape
Sleep 200ms
Ctrl+U
Type "explorer"
Sleep 400ms
Enter
Wait+Screen /Test Action/
Sleep 600ms
Enter
Wait+Screen /Failed! +- Failed: +1/
Wait+Screen /Source locations added to quickfix/
Sleep 3s

# Beat 6: the quickfix list leads to the failed assertion.
Escape
Sleep 200ms
Escape
Sleep 400ms
Type ":cfirst"
Enter
Wait+Screen /public void TrimsTheName/
Sleep 2s

# Beat 7: fix the class.
Type ":buffer Greeting.cs"
Enter
Wait+Screen /public static string For/
Type ":%s/{name}/{name.Trim()}/"
Enter
Type ":write"
Enter
Sleep 1500ms

# Beat 8: run the tests again.
Type ":DotnetManager"
Enter
Wait+Screen /Dotnet Manager/
Sleep 500ms
Enter
Wait+Screen /Test Action/
Sleep 400ms
Enter
Wait+Screen /Passed! +- Failed: +0/
Wait+Screen /\[Done\]/
Sleep 3s

Hide
Escape
Sleep 200ms
Escape
Sleep 200ms
Type ":qa!"
Enter
Wait
Type "exit"
Enter
Sleep 500ms
