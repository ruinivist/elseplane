# Canvas

Everything needed to show and edit one open canvas. It knows nothing about the
saved library, GitHub or the Settings dialog: `app/` puts the page together and
passes in what the canvas needs.

The folders build on each other, from plain values up to the screen:
`document/`, `geometry/`, `session/`, `search/`, `input/`, `widgets/`,
`elements/`, `view/`. Put code in the earliest folder that can hold it, so
rules stay usable without a widget.

- `document/` holds saved values and what can be read from them alone, such as
  links and attachment references.
- `geometry/` works out where things are. It has no state and loads nothing.
- The other folders each have a README.

**Goes elsewhere:** files and folders (`library/`), import and export
(`project/`), picture and PDF storage (`attachments/`), controls that are not
about the canvas (`ui/`).
