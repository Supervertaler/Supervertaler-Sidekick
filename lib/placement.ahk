; ---------------------------------------------------------------------------
; Where the main window opens: on the monitor the mouse pointer is on.
;
; The window used to reopen exactly where it was last closed, which on two
; monitors meant it could come up on the one you were not looking at. It still
; remembers its size, and its place within a monitor, but the monitor is now
; always the pointer's.
;
; MW_PlaceOnPointerMonitor is arithmetic only - no window, no screen - so that
; tools\window-placement-test.ahk can run it against made-up monitor layouts.
; ---------------------------------------------------------------------------

; Always wholly inside that monitor's work area, shrunk if it does not fit.
; Sidekick is "system DPI aware": Windows stretches the whole window to suit
; whichever monitor it decides the window is on. With a 125% monitor beside a
; 250% laptop panel, a window that hung over the edge onto the panel was
; counted as the panel's and drawn at twice the size, sprawling back across
; the 125% monitor with double-size text (measured 4 Dec 2026). A window
; that stays inside one monitor is always drawn at that monitor's scale.
;
; x, y        the saved top-left corner, or "" if none was saved
; w, h        the window's size
; px, py      the pointer
; monitors    one entry per monitor: [left, top, right, bottom,
;             workLeft, workTop, workRight, workBottom]
; All in raw screen pixels. Returns [x, y, w, h]; x and y are "" only when
; there was no saved position and the pointer is on no monitor, leaving the
; caller to let Windows choose.
MW_PlaceOnPointerMonitor(x, y, w, h, px, py, monitors) {
    target := MW_MonitorAt(px, py, monitors)
    saved  := (x != "" && y != "")
    source := saved ? MW_MonitorAt(x + w // 2, y + h // 2, monitors) : 0

    if !target {
        ; Should not happen; if it does, the monitor the saved position is
        ; on, and Windows' choice when that is on none.
        if !source
            return ["", "", w, h]
        target := source
    }

    t := monitors[target]
    if (source = target) {
        nx := x, ny := y                ; already here: where it was put
    } else if source {
        ; The same distance from the corner of this monitor as it was from
        ; the corner of that one.
        s  := monitors[source]
        nx := t[5] + (x - s[5])
        ny := t[6] + (y - s[6])
    } else {
        ; No saved position, or one on a monitor that is no longer attached.
        nx := t[5] + (t[7] - t[5] - Min(w, t[7] - t[5])) // 2
        ny := t[6] + (t[8] - t[6] - Min(h, t[8] - t[6])) // 2
    }

    ; No bigger than the work area, and wholly inside it.
    w  := Min(w, t[7] - t[5])
    h  := Min(h, t[8] - t[6])
    nx := Max(t[5], Min(nx, t[7] - w))
    ny := Max(t[6], Min(ny, t[8] - h))
    return [nx, ny, w, h]
}

; The index of the monitor a point is on, or 0.
MW_MonitorAt(px, py, monitors) {
    for i, m in monitors {
        if (px >= m[1] && px < m[3] && py >= m[2] && py < m[4])
            return i
    }
    return 0
}

; The attached monitors, in the shape MW_PlaceOnPointerMonitor takes.
MW_Monitors() {
    list := []
    Loop MonitorGetCount() {
        try {
            MonitorGet(A_Index, &l, &t, &r, &b)
            MonitorGetWorkArea(A_Index, &wl, &wt, &wr, &wb)
            list.Push([l, t, r, b, wl, wt, wr, wb])
        }
    }
    return list
}
