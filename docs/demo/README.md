# Record the demo

[record.lua](record.lua) records the README GIFs in disposable sessions, one for each tape.
A session cannot read your Neovim configuration, your data or your home directory.

| Asset | Tape | Story |
| --- | --- | --- |
| `docs/images/demo.gif` | [demo.tape](demo.tape) | The manager selects the startup project, builds it and runs it. The shell then runs the built assembly. |
| `docs/images/tests.gif` | [tests.tape](tests.tape) | The output panel answers a program that asks for a name. The Test Explorer finds a failed test, an edit fixes the class, and the tests pass. |

## Record

The host needs Linux with user namespaces, Nix and Git.
It also needs Bash, `script` and `unshare` from util-linux, `ip` from iproute2, and `fc-match` from fontconfig.
One nixpkgs revision pins [VHS](https://github.com/charmbracelet/vhs), ffmpeg, Neovim, the .NET SDK and the font.

1. Commit the recorder, the tapes and the fixtures. Push the commit to `main`.
2. Run the recorder from the repository root:

   ```sh
   nix shell github:NixOS/nixpkgs/9166c1c574e359658c018c4a8a852ded7e553a18#{vhs,ffmpeg,neovim,dotnet-sdk_10} -c nvim -l docs/demo/record.lua
   ```

3. Inspect the first, the middle and the last frame of each GIF, and the frame of each beat.
4. Commit the GIFs. Write `Recorded from commit <sha>.` in the commit body, with the commit that the recorder printed.

Never run the recorder automatically. Only the comet.nvim fetch and the NuGet restore need the network, and they run outside the session.

| Option | Effect |
| --- | --- |
| `--out DIR` | Also copy the GIF, the tape, the transcript and the status file of each tape to `DIR/<tape>`. |
| `--rehearse` | Record a commit that is not on `origin/main` into `--out`. Publish nothing. |
| `--tape NAME` | Rehearse only this tape. |

## What a run does

1. It stops unless the worktree is clean and `HEAD` is an ancestor of `origin/main`.
2. It builds the pinned font and writes a fontconfig file that knows no other font.
3. For each tape, it creates a new session home in a temporary directory under `/var/tmp`.
4. It runs `dotnet help` in the session, so the first-use banner of the SDK does not show on camera.
5. It runs each tape in VHS. ffmpeg reduces each GIF to 15 frames each second and 256 colors.
6. It runs the gates. Then it replaces all GIFs in `docs/images/`, or none. It removes each other GIF or PNG there.
7. It removes the temporary directory.

## The session

Each command runs in new user, mount, UTS, network and PID namespaces, with the user ID 1000.
There, `/home` holds only the account `demo`, `/tmp` is empty, and the host name is `demo`.
The network namespace has no interface but loopback.
The PID namespace ends each .NET build server with the session.
The environment holds only `HOME`, `USER`, `LOGNAME`, `SHELL`, `PATH`, `TERM`, `COLORTERM`, `LANG` and the status file path.
`PATH` keeps your entries that resolve outside `/home`. Neovim and `dotnet` must come from the pinned revision.

The session home holds these parts:

- `~/.local/share/nvim/site/pack/demo/start/dotnet-cli.nvim` is a clone of the recorded commit, without its remote.
- `~/.local/share/nvim/site/pack/demo/start/comet.nvim` is at the `COMET_REVISION` of `.github/workflows/validate.yml` in the recorded commit. So the demo shows the pair that CI tests.
- `~/.config/nvim/init.lua` holds only `require("dotnet-cli").setup()`. The session has no plugin manager and no color scheme.
- `~/Demo` is a copy of [fixture/Demo](fixture/Demo), a console project that needs no NuGet package.
- For `tests.tape`, `~/Greeter` is a copy of [fixture/Greeter](fixture/Greeter), a solution with a console project and an xUnit project. `Greeting.cs` has a deliberate defect.

These are the limits of the session:

- The session has no network and no plugin manager. It loads the two plugins as packages.
- The hidden setup of `tests.tape` fills the NuGet cache of the session home before the session starts. `packages.lock.json` pins the version and the hash of each package. The session then restores the solution from that cache, without the network.
- The .NET SDK, Neovim, VHS, ffmpeg and the font come from the pinned nixpkgs revision.
- `dotnet help` runs before the tape, so the first-use banner does not show.
- The speed factor is 1. No stand-in exists.

## Gates

A gate that fails publishes nothing.

- **Source.** The worktree is clean, and `HEAD` is on `origin/main`. `--rehearse` skips the second check.
- **Tape.** The first typed line of each tape is hidden and enters the session.
- **Font.** `fc-match` resolves the regular and the bold font to the pinned package.
- **Tools.** In the session, `nvim` and `dotnet` come from `/nix/store`, and `dotnet --version` is the pinned SDK version.
- **Plugins.** The plugin clone is at the recorded commit, and comet.nvim is at `COMET_REVISION`.
- **Clean trees.** The two plugin checkouts have no change before and after each tape.
- **Project.** Before and after each tape, the project holds only the files of its fixture, build output aside. After it, the files equal the fixture. Only `tests.tape` changes a file: `Greeting.cs` then has the one edit of the story.
- **Beats.** Each `Wait+Screen` of a tape matches. A beat that fails stops VHS.
- **Statuses.** The shell ran only the commands that `TAPES` lists for the tape, each with status 0.
- **Story of `demo.tape`.** `Demo.dll` exists, and one saved selection holds the project `Demo.csproj` and the configuration `Debug`. The transcript shows the greeting after the last command.
- **Story of `tests.tape`.** The transcript shows, in this order: the question, the greeting, one failed test, the quickfix message and two passed tests.
- **Logger.** The transcript holds no progress time of the MSBuild terminal logger, such as `(0.1s)`.
- **Identifiers.** The transcript, without terminal controls, holds none of the patterns below.
- **Budget.** Each GIF is 1280x720 and 2 000 000 bytes or smaller. `demo.gif` is 30 s or shorter, and `tests.gif` is 50 s or shorter.

The identifier gate searches for these patterns, with your account and host name:

- `-dirty`
- `/home/<account>` and `C:\Users\<account>`
- `<account>@` and `@<hostname>`
- An email address other than `git@<host>`

`Program.cs` builds the greeting from two strings, so a wait for the greeting matches only program output.
