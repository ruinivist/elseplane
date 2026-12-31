<h1>
  <picture>
    <source media="(prefers-color-scheme: light)" srcset="assets/brand/elseplane-wordmark-light.svg">
    <img src="assets/brand/elseplane-wordmark.svg" alt="Elseplane" width="409">
  </picture>
</h1>

[![Open Elseplane](https://img.shields.io/badge/try-elseplane-5c86d6)](https://elseplane.ruiny.de/)
[![Test and deploy](https://github.com/ruinivist/elseplane/actions/workflows/deploy.yml/badge.svg?branch=main)](https://github.com/ruinivist/elseplane/actions/workflows/deploy.yml)

It's my small infinite canvas with

- support for _Markdown_ and `code`
- a Git commit approach to sync
- self-hostable

[This README exists as a canvas too!](https://elseplane.ruiny.de/s/gh/ruinivist/elseplane/docs/examples/what-is-all-this-about/what-is-all-this-about.canvas.json?branch=main)

![Elseplane canvas](docs/artifacts/elseplane-screenshot.png)

## Some technical details

The app itself is entirely in Flutter. Web is the only platform supported at the moment, though given the app is in flutter I plan to support linux too. You can edit with a mouse, keyboard, touchpad, or stylus. Touchscreen editing is still limited.

A small token mediator handles GitHub sign-in. After that, the app itself does the fetching and committing. You can run both with Docker. [Self-hosting guide](docs/Self-hosting.md)

If there's something you'd like Elseplane to do, [open an issue](https://github.com/ruinivist/elseplane/issues).

---

## For devs

You'll need Git, Make, and Flutter with Dart 3.13 or newer in the 3.x series. CI uses Flutter 3.50.3. Install Chrome to run the app in debug mode.

```sh
git clone https://github.com/ruinivist/elseplane.git
cd elseplane
flutter pub get
make run
```

`make run` prepares the web workers and opens Elseplane in Chrome, defaulting to `http://127.0.0.1:3000`. You can edit canvases right away. For GitHub sign-in and commits from your local build, follow the [local GitHub setup guide](docs/playbooks/github-setup.md).

To build the release version, run `make build` in the repo. The output goes to `build/web`. If you have Python 3, you can serve it locally with `python3 -m http.server 8000 --bind 127.0.0.1 --directory build/web` and open `http://127.0.0.1:8000`.

For more commands, see the [development guide](docs/playbooks/development.md). For architecture and open work, see the [documentation map](docs/README.md) and [backlog](docs/backlog.md).
