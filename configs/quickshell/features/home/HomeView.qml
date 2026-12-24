import QtQuick
import Quickshell
import Quickshell.Widgets
import "../../components/layout"

MenuPage {
    id: page

    readonly property string dashboardUrl: Quickshell.env("MONO_HOME_ASSISTANT_URL") || ""
    readonly property bool configured: dashboardUrl.length > 0
    property bool loaded: false

    contentItem: content
    onActiveChanged: {
        if (active)
            loaded = true;
    }

    ClippingRectangle {
        id: content

        anchors.fill: parent
        implicitHeight: page.tokens.px(760)
        color: page.tokens.background
        radius: page.tokens.windowRadius

        Text {
            anchors.centerIn: parent
            visible: !page.configured
            width: parent.width - page.tokens.sectionSpacing * 2
            text: "Set MONO_HOME_ASSISTANT_URL and restart Quickshell."
            color: page.tokens.muted
            font.family: page.tokens.fontFamily
            font.pixelSize: page.tokens.bodySize
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
        }

        Loader {
            anchors.fill: parent
            active: page.loaded && page.configured
            onActiveChanged: {
                if (active)
                    setSource("HomeDashboard.qml", {tokens: page.tokens, url: page.dashboardUrl});
            }
        }
    }
}
