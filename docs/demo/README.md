# Record the demo

[record.lua](record.lua) records `docs/images/demo.gif` in a disposable session.
The session cannot read your Neovim configuration, your data or your home directory.

| Asset | Tape | Story |
| --- | --- | --- |
| `docs/images/demo.gif` | [demo.tape](demo.tape) | The manager selects the startup project, builds it and runs it. The shell then runs the built assembly. |

## Record

The host needs Linux with user namespaces, Nix and Git.
It also needs Bash, `script` and `unshare` from util-linux, and `fc-match` from fontconfig.
One nixpkgs revision pins [VHS](https://github.com/charmbracelet/vhs), ffmpeg, Neovim, the .NET SDK and the font.

1. Commit the recorder, the tape and the fixture. Push the commit to `main`.
2. Run the recorder from the repository root:

   ```sh
   nix shell github:NixOS/nixpkgs/9166c1c574e359658c018c4a8a852ded7e553a18#{vhs,ffmpeg,neovim,dotnet-sdk_10} -c nvim -l docs/demo/record.lua
   ```

3. Inspect the first, the middle and the last frame of the GIF, and the frame of each beat.
4. Commit the GIF. Write `Recorded from commit <sha>.` in the commit body, with the commit that the recorder printed.

Never run the recorder automatically. Only the comet.nvim fetch needs the network, and it runs outside the session.

| Option | Effect |
| --- | --- |
| `--out DIR` | Also copy the GIF, the tape, the transcript and the status file to `DIR`. |
| `--rehearse` | Record a commit that is not on `origin/main` into `--out`. Publish nothing. |

## What a run does

1. It stops unless the worktree is clean and `HEAD` is an ancestor of `origin/main`.
2. It builds the pinned font and writes a fontconfig file that knows no other font.
3. It creates the session home in a new temporary directory under `/var/tmp`.
4. It runs `dotnet help` in the session, so the first-use banner of the SDK does not show on camera.
5. It runs the tape in VHS. ffmpeg reduces the GIF to 15 frames each second and 256 colors.
6. It runs the gates. Then it replaces `docs/images/demo.gif`, and it removes each other GIF or PNG in `docs/images/`.
7. It removes the temporary directory.

## The session

Each command runs in new user, mount, UTS, network and PID namespaces, as the mapped root.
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

These are the limits of the session:

- The session has no network and no plugin manager. It loads the two plugins as packages.
- A project with NuGet packages cannot restore without the network.
- The .NET SDK, Neovim, VHS, ffmpeg and the font come from the pinned nixpkgs revision.
- `dotnet help` runs before the tape, so the first-use banner does not show.
- The speed factor is 1. No stand-in exists.

## Gates

A gate that fails publishes nothing.

- **Source.** The worktree is clean, and `HEAD` is on `origin/main`. `--rehearse` skips the second check.
- **Tape.** The first typed line of the tape is hidden and enters the session.
- **Font.** `fc-match` resolves the regular and the bold font to the pinned package.
- **Tools.** In the session, `nvim` and `dotnet` come from `/nix/store`, and `dotnet --version` is the pinned SDK version.
- **Plugins.** The plugin clone is at the recorded commit, and comet.nvim is at `COMET_REVISION`.
- **Clean trees.** The two plugin checkouts have no change before and after the tape.
- **Project.** Before the tape, `~/Demo` holds only the two fixture files. After it, the two files equal the fixture.
- **Beats.** Each `Wait+Screen` of the tape matches. A beat that fails stops VHS.
- **Statuses.** The shell ran only `nvim Program.cs` and `dotnet bin/Debug/net10.0/Demo.dll`, each with status 0.
- **Story.** `Demo.dll` exists, and one saved selection holds the project `Demo.csproj` and the configuration `Debug`. The transcript shows the greeting after the last command.
- **Logger.** The transcript holds no progress time of the MSBuild terminal logger, such as `(0.1s)`.
- **Identifiers.** The transcript, without terminal controls, holds none of the patterns below.
- **Budget.** The GIF is 1280x720, 30 s or shorter, and 2 000 000 bytes or smaller.

The identifier gate searches for these patterns, with your account and host name:

- `-dirty`
- `/home/<account>` and `C:\Users\<account>`
- `<account>@` and `@<hostname>`
- An email address other than `git@<host>`

`Program.cs` builds the greeting from two strings, so a wait for the greeting matches only program output.
