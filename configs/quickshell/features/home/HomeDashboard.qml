import QtQuick
import QtWebEngine

WebEngineView {
    id: dashboard

    required property QtObject tokens
    property bool loadFailed: false

    zoomFactor: 0.8
    backgroundColor: tokens.background
    // Create the profile after its storage properties have been initialized.
    Component.onCompleted: profile = savedProfile.instance()

    WebEngineProfilePrototype {
        id: savedProfile
        storageName: "tailhome"
        persistentCookiesPolicy: WebEngineProfile.AllowPersistentCookies
    }

    Shortcut {
        sequence: "F5"
        context: Qt.WindowShortcut
        enabled: dashboard.visible
        onActivated: dashboard.reload()
    }

    Text {
        anchors.centerIn: parent
        width: parent.width - dashboard.tokens.sectionSpacing * 2
        visible: dashboard.loading || dashboard.loadFailed
        text: dashboard.loading ? "Connecting to tailhome…" : "Unable to reach tailhome. Check Tailscale, then reload."
        color: dashboard.tokens.muted
        font.family: dashboard.tokens.fontFamily
        font.pixelSize: dashboard.tokens.bodySize
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
    }

    onLoadingChanged: request => {
        if (request.status === WebEngineView.LoadStartedStatus)
            loadFailed = false;
        else if (request.status === WebEngineView.LoadFailedStatus)
            loadFailed = true;
    }
}
