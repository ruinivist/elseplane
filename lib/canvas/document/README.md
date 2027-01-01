# Document

What a saved canvas contains: its elements, outline, background and view, and
how they turn into JSON. Values never change; an edit makes a new document.

**Belongs here:** saved fields, default and minimum sizes, the rules every valid
document follows, what can be read from a document alone, such as its links and
attachments, and functions that work out a changed outline.

**Goes elsewhere:**

- Changing the open document: `session/`.
- Positions and sizes worked out from it: `geometry/`.
- How a saved color or font looks: `widgets/` and `theme/`.
- Files and folders around the document: `project/` and `library/`.
