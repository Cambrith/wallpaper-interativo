// Tela de configuração padrão do Plasma: só o essencial.
// Os ajustes completos ficam no painel do canto inferior direito da área de trabalho.
import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

Kirigami.FormLayout {
    id: root

    property alias cfg_VideoUrl: videoField.text
    property alias cfg_MusicFolder: musicField.text

    Kirigami.InlineMessage {
        Kirigami.FormData.isSection: true
        Layout.fillWidth: true
        visible: true
        type: Kirigami.MessageType.Information
        text: "Os ajustes completos (animação, efeitos, relógio, player, músicas e layout) ficam na própria área de trabalho: passe o mouse no canto inferior direito e clique na engrenagem."
    }

    RowLayout {
        Kirigami.FormData.label: "Vídeo:"
        TextField {
            id: videoField
            Layout.minimumWidth: Kirigami.Units.gridUnit * 18
        }
        Button {
            icon.name: "document-open"
            onClicked: videoDialog.open()
        }
    }
    RowLayout {
        Kirigami.FormData.label: "Pasta de músicas:"
        TextField {
            id: musicField
            Layout.minimumWidth: Kirigami.Units.gridUnit * 18
        }
        Button {
            icon.name: "folder-open"
            onClicked: folderDialog.open()
        }
    }

    FileDialog {
        id: videoDialog
        title: "Escolha o vídeo"
        nameFilters: ["Vídeos (*.mp4 *.webm *.mkv *.mov)", "Todos os arquivos (*)"]
        onAccepted: videoField.text = selectedFile.toString()
    }
    FolderDialog {
        id: folderDialog
        title: "Escolha a pasta de músicas"
        onAccepted: musicField.text = selectedFolder.toString()
    }
}
