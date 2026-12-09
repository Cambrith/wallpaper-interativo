// Diz se há janela maximizada ou em tela cheia cobrindo esta tela
// (na atividade e área de trabalho virtual atuais).
import QtQuick
import org.kde.taskmanager as TaskManager

Item {
    id: root
    property var screenGeometry
    property bool coveredExists: false

    function update() {
        let covered = false;
        for (let i = 0; i < tasks.count; i++) {
            const idx = tasks.index(i, 0);
            if (!tasks.data(idx, TaskManager.AbstractTasksModel.IsWindow))
                continue;
            if (tasks.data(idx, TaskManager.AbstractTasksModel.IsMaximized) || tasks.data(idx, TaskManager.AbstractTasksModel.IsFullScreen)) {
                covered = true;
                break;
            }
        }
        coveredExists = covered;
    }

    function activateAgentWindow(agentId) {
        const matchers = {
            antigravity: ["antigravity"],
            claude: ["claude"],
            nod: ["io.n8n.nod", "nod"],
            minerva: ["minerva", "auren"],
            minerva_dev: ["minerva", "auren"],
            codex: ["chatgpt"],
            copilot: ["copilot"],
            deepseek: ["deepseek"],
            cursor: ["cursor"]
        };
        const needles = matchers[String(agentId || "").toLowerCase()];
        if (!needles)
            return false;
        for (let i = 0; i < allTasks.count; i++) {
            const idx = allTasks.index(i, 0);
            if (!allTasks.data(idx, TaskManager.AbstractTasksModel.IsWindow))
                continue;
            const appId = String(allTasks.data(idx, TaskManager.AbstractTasksModel.AppId) || "").toLowerCase();
            const appName = String(allTasks.data(idx, TaskManager.AbstractTasksModel.AppName) || "").toLowerCase();
            if (needles.some(n => appId.indexOf(n) >= 0 || appName.indexOf(n) >= 0)) {
                allTasks.requestActivate(idx);
                return true;
            }
        }
        return false;
    }

    TaskManager.ActivityInfo {
        id: activityInfo
    }

    TaskManager.VirtualDesktopInfo {
        id: virtualDesktopInfo
    }

    TaskManager.TasksModel {
        id: allTasks
        groupMode: TaskManager.TasksModel.GroupDisabled
        filterMinimized: false
        filterByScreen: false
        filterByActivity: false
    }

    TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupDisabled
        activity: activityInfo.currentActivity
        filterByActivity: true
        screenGeometry: root.screenGeometry
        filterByScreen: !!root.screenGeometry
        filterMinimized: true
        onDataChanged: Qt.callLater(root.update)
        onCountChanged: Qt.callLater(root.update)
        Component.onCompleted: {
            if (tasks.hasOwnProperty("filterByCurrentVirtualDesktop")) {
                tasks.filterByCurrentVirtualDesktop = true;
            } else {
                tasks.virtualDesktop = Qt.binding(() => virtualDesktopInfo.currentDesktop);
                tasks.filterByVirtualDesktop = true;
            }
            Qt.callLater(root.update);
        }
    }
}
