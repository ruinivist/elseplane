# Elements

How each element type looks and is edited. Each type has its own folder with its
widget, the resources it keeps while scrolled out of view, and its options.

**This folder itself** holds what all types share: the base for kept resources
and the code languages. Shared Markdown is in `markdown/`.

**Types never import each other.** Move what two types need up to this folder,
to `markdown/`, or to `widgets/` if it is a control.

**Goes elsewhere:** saved fields (`document/`), sizes and hit tests that need no
widget (`geometry/`), edits (`session/`), choosing which option panel to show
(`view/`).

Read the [element guide](AGENTS.md) before changing one.
