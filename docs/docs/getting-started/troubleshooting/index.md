# Troubleshooting

Solutions to problems that can appear after installing MIB or moving to a new version.

---

## Pen tablet does not draw

With a Wacom or another pen tablet on Windows, the pen may move the image instead of drawing with the
[Brush](../../user-interface/panels/segm/segm-brush.md), so that only a double tap leaves a dot. The
cause is the **Windows Ink** setting of the tablet driver; switch it off for MIB:

1. Open **Wacom Tablet Properties** (in newer drivers: **Wacom Center → Pen settings**).
2. On the **Mapping** tab, clear **Use Windows Ink**.
3. Restart MIB.

If the pen still moves the image, open **Windows Settings → Bluetooth & devices → Pen & Windows Ink**
and switch off the option that turns *press and hold* into a right-click.

!!! tip "Keep Windows Ink for other programs"
    MIB does not use pen pressure, so nothing is lost in MIB. Some other programs, for example
    Photoshop, need Windows Ink for pen pressure. To keep it there, add MIB as an application in the
    Wacom settings (add MATLAB instead, when you start MIB from MATLAB) and clear **Use Windows Ink**
    only for that application.

To pan the image with the pen, use the touch screen shortcut in
[Key and mouse shortcuts](../../user-interface/key-and-mouse-shortcuts.md#combination-of-mouse-and-keys).

---

*Back to [MIB](../../index.md) | [Getting started](../index.md)*
