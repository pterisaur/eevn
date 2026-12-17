// Generated from the design reference script bp.py (Cool to warm B+ vibrant). Do not edit by hand.
// far/ansi-light and far/ansi-dark were regenerated from Takti on 2026-12-15 when full crimson moved to 1.5x the share.
// The emoji lines are one row with "|" as the pace mark (2026-12-15).
// 2026-12-16: every line was rewritten mechanically from the bp.py output for the shorter wording ("Claude budget:", no "today" or carry-over, short pace words) and two-space gaps (no-break in chat); bp.py itself was not rerun.
// 2026-12-16, later: regenerated from Takti for the Month row (at most 10 cells, each the average of an equal slice of workdays) and the two-space gap after "Claude budget:".
// 2026-12-16, later: regenerated from Takti for the Month row (at most 10 cells, each the average of an equal slice of workdays) and the two-space gap after "Claude budget:". far/emoji was regenerated from Takti on 2026-12-15 when the chat red square threshold moved from 1.25x to 1.5x the share.
// 2026-12-16, last: the ansi lines regenerated from Takti when the default palette took the owner's approved fills (blue 337DFD/54A2FF, purple AC51FB/C280FF, red C2184A/FF5C7C).
enum BPGolden {
    static let output: [String: String] = [
        "behind/emoji": "🔵 Claude budget:  Today  🟦⬜⬜⬜⬜|⬜⬜⬜⬜⬜  $10 of $107  •  behind pace",
        "behind/ansi-light": "🔵 Claude budget:  \u{1B}[0mToday  \u{1B}[0;38;2;51;125;253m▉\u{1B}[0;38;2;220;221;226m▉\u{1B}[0;38;2;220;221;226m▉\u{1B}[0;38;2;220;221;226m▉\u{1B}[0;38;2;220;221;226m▉\u{1B}[0;1m|\u{1B}[0;38;2;220;221;226m▉\u{1B}[0;38;2;220;221;226m▉\u{1B}[0;38;2;220;221;226m▉\u{1B}[0;38;2;220;221;226m▉\u{1B}[0;38;2;220;221;226m▉\u{1B}[0m  $10 of $107  •  behind pace",
        "behind/ansi-dark": "🔵 Claude budget:  \u{1B}[0mToday  \u{1B}[0;38;2;84;162;255m▉\u{1B}[0;38;2;60;62;70m▉\u{1B}[0;38;2;60;62;70m▉\u{1B}[0;38;2;60;62;70m▉\u{1B}[0;38;2;60;62;70m▉\u{1B}[0;1m|\u{1B}[0;38;2;60;62;70m▉\u{1B}[0;38;2;60;62;70m▉\u{1B}[0;38;2;60;62;70m▉\u{1B}[0;38;2;60;62;70m▉\u{1B}[0;38;2;60;62;70m▉\u{1B}[0m  $10 of $107  •  behind pace",
        "on/emoji": "🟣 Claude budget:  Today  🟪🟪🟪🟪🟪|⬜⬜⬜⬜⬜  $27 of $54  •  on pace",
        "on/ansi-light": "🟣 Claude budget:  \u{1B}[0mToday  \u{1B}[0;38;2;172;81;251m▉\u{1B}[0;38;2;172;81;251m▉\u{1B}[0;38;2;172;81;251m▉\u{1B}[0;38;2;172;81;251m▉\u{1B}[0;38;2;172;81;251m▉\u{1B}[0;1m|\u{1B}[0;38;2;220;221;226m▉\u{1B}[0;38;2;220;221;226m▉\u{1B}[0;38;2;220;221;226m▉\u{1B}[0;38;2;220;221;226m▉\u{1B}[0;38;2;220;221;226m▉\u{1B}[0m  $27 of $54  •  on pace",
        "on/ansi-dark": "🟣 Claude budget:  \u{1B}[0mToday  \u{1B}[0;38;2;194;128;255m▉\u{1B}[0;38;2;194;128;255m▉\u{1B}[0;38;2;194;128;255m▉\u{1B}[0;38;2;194;128;255m▉\u{1B}[0;38;2;194;128;255m▉\u{1B}[0;1m|\u{1B}[0;38;2;60;62;70m▉\u{1B}[0;38;2;60;62;70m▉\u{1B}[0;38;2;60;62;70m▉\u{1B}[0;38;2;60;62;70m▉\u{1B}[0;38;2;60;62;70m▉\u{1B}[0m  $27 of $54  •  on pace",
        "mostly/emoji": "🟣 Claude budget:  Today  🟪🟪🟪🟪🟪|⬜⬜⬜⬜⬜  $25 of $54  •  on pace",
        "mostly/ansi-light": "🟣 Claude budget:  \u{1B}[0mToday  \u{1B}[0;38;2;172;81;251m▉\u{1B}[0;38;2;172;81;251m▉\u{1B}[0;38;2;172;81;251m▉\u{1B}[0;38;2;172;81;251m▉\u{1B}[0;38;2;172;81;251m▉\u{1B}[0;1m|\u{1B}[0;38;2;220;221;226m▉\u{1B}[0;38;2;220;221;226m▉\u{1B}[0;38;2;220;221;226m▉\u{1B}[0;38;2;220;221;226m▉\u{1B}[0;38;2;220;221;226m▉\u{1B}[0m  $25 of $54  •  on pace",
        "mostly/ansi-dark": "🟣 Claude budget:  \u{1B}[0mToday  \u{1B}[0;38;2;194;128;255m▉\u{1B}[0;38;2;194;128;255m▉\u{1B}[0;38;2;194;128;255m▉\u{1B}[0;38;2;194;128;255m▉\u{1B}[0;38;2;194;128;255m▉\u{1B}[0;1m|\u{1B}[0;38;2;60;62;70m▉\u{1B}[0;38;2;60;62;70m▉\u{1B}[0;38;2;60;62;70m▉\u{1B}[0;38;2;60;62;70m▉\u{1B}[0;38;2;60;62;70m▉\u{1B}[0m  $25 of $54  •  on pace",
        "far/emoji": "🔴 Claude budget:  Month  🟦🟦🟦🟦🟦🟥|⬜⬜  ▢    ▢    $1.0k of $1.3k  •  ahead of pace",
        "far/ansi-light": "🔴 Claude budget:  \u{1B}[0mMonth  \u{1B}[0;38;2;186;64;147m▉\u{1B}[0;38;2;185;65;152m▉\u{1B}[0;38;2;191;46;104m▉\u{1B}[0;38;2;191;44;101m▉\u{1B}[0;38;2;187;60;134m▉\u{1B}[0;38;2;194;24;74m▉\u{1B}[0;1m|\u{1B}[0;38;2;220;221;226m▉\u{1B}[0;38;2;220;221;226m▉\u{1B}[0;38;2;220;221;226m▁\u{1B}[0;38;2;220;221;226m▁\u{1B}[0m  $1.0k of $1.3k  •  ahead of pace",
        "far/ansi-dark": "🔴 Claude budget:  \u{1B}[0mMonth  \u{1B}[0;38;2;231;113;179m▉\u{1B}[0;38;2;230;114;183m▉\u{1B}[0;38;2;246;102;147m▉\u{1B}[0;38;2;247;101;144m▉\u{1B}[0;38;2;236;110;170m▉\u{1B}[0;38;2;255;92;124m▉\u{1B}[0;1m|\u{1B}[0;38;2;60;62;70m▉\u{1B}[0;38;2;60;62;70m▉\u{1B}[0;38;2;60;62;70m▁\u{1B}[0;38;2;60;62;70m▁\u{1B}[0m  $1.0k of $1.3k  •  ahead of pace",
    ]
}
