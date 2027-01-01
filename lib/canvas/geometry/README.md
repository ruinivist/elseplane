# Geometry

Works out where things are: bounds, arrow and pen paths, frame areas, hit tests
and resizing. Each function takes values and returns values.

**Belongs here:** a calculation that needs no widget, keeps no state and loads
nothing.

**Goes elsewhere:**

- Deciding what a press or edit does: `input/` and `session/`.
- Sizes only a mounted widget knows: `view/`.
- Painting the result: `elements/`.
