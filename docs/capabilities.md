# .NET capability guide

This plugin targets local SDK-style C# projects. Neovim LSP with Roslyn provides language intelligence, and nvim-dap with netcoredbg provides debugging. A feature that depends on an SDK tool, an extension or a package reports that dependency when you use it.

| Workflow | Support | Provider or limit |
| --- | --- | --- |
| Console, library and ASP.NET Core projects: create, build and run | Native manager actions | The installed .NET SDK. The plugin builds a library, but cannot launch it. |
| `.csproj`, `.sln` and `.slnx` discovery | Native | Each workspace root has its own project selection. |
| Startup selection that persists across restarts | Native | The plugin reuses a valid selection, or else the only runnable non-test project. More than one candidate opens a picker. A missing selection stops the launch. |
| Command input and completion | Native manager page | SDK suggestions, project paths and quoted arguments. The command runs without a shell. |
| Build configuration, target framework and Project launch profile | Native | MSBuild evaluation gives the output path. The plugin omits IIS Express profiles. |
| C# completion, rename, code actions and navigation | Editor integration | Configure Roslyn LSP in Neovim. |
| Local CoreCLR launch and attach | Optional | nvim-dap and netcoredbg. Breakpoints, the stack, steps and watches use nvim-dap and its UI. |
| VSTest and Microsoft.Testing.Platform | Native commands | MTP needs a compatible SDK and the extension options that `dotnet test --help` lists. |
| Coverage | Optional | VSTest needs the XPlat Code Coverage collector. MTP needs its coverage extension. |
| NuGet packages, central versions and lockfiles | Native commands and file editing | The plugin opens `Directory.Packages.props` for editing. NuGet changes the packages and restores them. |
| EF Core migrations and local database update | Optional | The `dotnet-ef` global or local tool, and the EF packages of the project. |
| User secrets and HTTPS development certificate | Native CLI actions | You type each secret value in a secret prompt. |
| Counters, trace and dump | Optional | The matching global or local .NET diagnostic tools. The artifacts stay local. |
| Pack and local publish | Native | Options for the profile, the runtime ID, self-contained, single-file and the output. |
| Legacy .NET Framework, Visual Studio designers, cloud and remote services | Outside scope | The plugin does not claim Visual Studio feature parity for these workflows. |

## Platform validation

Run `just all` for the hermetic behavior checks.
Run `just test-integration` for the native SDK, process and restart checks.
Run `just test-debug` for the build, launch, breakpoint, attach, pause and disconnect checks.
These entry points run on Windows and Linux, with isolated state and generated fixtures.
The Linux integration fixture was built with .NET SDK 10.0.112.
The debug fixture requires the .NET 10 SDK and netcoredbg 3.2.0-1092 or newer.
Run `:checkhealth dotnet-cli` to inspect the optional tools.
