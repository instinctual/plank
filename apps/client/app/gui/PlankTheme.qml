import QtQuick

// INS UI Workspace palette. Keep the launcher and the independently loaded
// session scene on the same tokens without a runtime theme library.
QtObject {
    readonly property color canvas: "#292c30"
    readonly property color chrome: "#2b2f34"
    readonly property color tableHead: "#30343a"
    readonly property color row: "#25282c"
    readonly property color rowAlt: "#222528"
    readonly property color inset: "#202328"
    readonly property color field: "#1d1f22"
    readonly property color track: "#151719"
    readonly property color surface: canvas
    readonly property color surfaceRaised: "#35383c"
    readonly property color surfaceHover: "#393d42"
    readonly property color surfacePressed: "#494d52"
    readonly property color control: "#494d52"
    readonly property color controlHover: "#545b62"
    readonly property color line: "#17191c"
    readonly property color outline: "#484e55"
    readonly property color hairline: "#34383e"
    readonly property color border: "#535960"
    readonly property color borderSubtle: outline

    readonly property color textPrimary: "#edf0f4"
    readonly property color detail: "#c1c8d1"
    readonly property color soft: "#a9b3be"
    readonly property color textSecondary: detail
    readonly property color textDisabled: "#969da6"
    readonly property color accent: "#9ad4ff"
    readonly property color focus: "#77baf0"
    readonly property color selected: "#2d495f"
    readonly property color selectedText: "#f1f6fb"
    readonly property color selectedDetail: "#bdd2e4"
    readonly property color selectedRule: "#415d75"
    readonly property color accentSoft: selected
    readonly property color action: "#3478a7"
    readonly property color actionHover: "#4089ba"
    readonly property color accentText: "#ffffff"
    readonly property color success: "#80d7ad"
    readonly property color warning: "#efbf74"
    readonly property color danger: "#ffaaaa"

    readonly property int radiusSmall: 4
    readonly property int radiusMedium: 6
    readonly property int radiusLarge: 8
    readonly property int spaceSmall: 6
    readonly property int spaceMedium: 12
    readonly property int spaceLarge: 20
}
