# Contribute to Orbynx for Mac

Thanks for your interest in Orbynx. This guide explains how to set up the project, test a change, and
propose it.

## Set up

Follow [Build and install](README.md#build-and-install) in the README. Keep `orbynx-shared`,
`orbynx-mac`, and `orbynx-android` in the same folder.

If Xcode can't find `OrbynxNoise` or `OrbynxProtocol`, the shared packages are missing or out of date.
Run `cargo apple` and `cargo proto` in `orbynx-shared` again.

Select your own team to sign the app, but don't include that change in a pull request.

## Run the app

The following scripts build and run the app from the terminal:

| Command | What it does |
| --- | --- |
| `scripts/run.sh` | Builds and opens the app, and follows its log. |
| `scripts/install.sh` | Installs both apps, the phone first. |
| `scripts/install.sh --mac` | Installs only the Mac app. |
| `scripts/install.sh --android` | Installs only the Android app. |
| `scripts/install.sh --pair` | Pairs with a phone over wireless debugging, and then installs both apps. |

Each script explains its other options at the top of its file.

## Test your change

The tests use Swift Testing. Run all of them before you propose a change:

```bash
scripts/test.sh
```

While you work, run only a part of them:

```bash
scripts/test.sh Security
```

```bash
scripts/test.sh PairingServiceTests
```

`scripts/test.sh --list` shows every module and its suites. The tests never reach your own phones, and
use a made-up phone with the real Noise library instead.

Add tests for every change to parsing, encryption, framing, or trust.

## Make a change

- Read the part of [AGENTS.md](AGENTS.md) about the module first. It lists the rules that the code
  relies on and that the compiler can't check.
- Keep the direction of the dependencies: App, Features, Communication, Security. All of them can use
  Shared. [The architecture](docs/architecture.md) shows them.
- Ask before you add a dependency or change anything about encryption.
- Never log keys, messages, names, numbers, or paths.
- If a module gains, loses, or changes a responsibility, update `AGENTS.md` in the same change.

### Change what the devices say to each other

The messages are a contract with the Android app, so they need a change in all three repositories.
Follow [Test the messages](https://github.com/Orbynx/orbynx-shared#test-the-messages) in
`orbynx-shared`, and update the table in `AGENTS.md`.

## Propose it

1. Create a branch.
2. Write commit messages like the existing ones, such as `feat(files): sort by date` or
   `fix(calls): keep the timer steady`.
3. Open a pull request that says what changed, why, and how you tested it. Say plainly what you
   didn't test, above all on a real phone.

Report security problems as [the security policy](SECURITY.md) describes, not in a public issue.

By contributing, you agree that your work is available under the [MIT License](LICENSE).
