// Controllers are registered explicitly rather than auto-loaded from the
// filesystem. It is three extra lines per controller and it means you can find
// every registration by reading one file.
import { Application } from "@hotwired/stimulus"

import ClipboardController from "./clipboard_controller"
import CrowdController from "./crowd_controller"
import DropdownController from "./dropdown_controller"
import AutosubmitController from "./autosubmit_controller"
import ChecklistController from "./checklist_controller"
import ConfirmController from "./confirm_controller"
import FlashController from "./flash_controller"
import GroupedController from "./grouped_controller"
import HiddenProjectsController from "./hidden_projects_controller"
import InviteController from "./invite_controller"
import ModalController from "./modal_controller"
import QuickAddController from "./quick_add_controller"
import RichTextEditorController from "./rich_text_editor_controller"
import SortableController from "./sortable_controller"
import StuckController from "./stuck_controller"
import TabsController from "./tabs_controller"
import TilesController from "./tiles_controller"
import ToggleController from "./toggle_controller"

const application = Application.start()
application.debug = false
window.Stimulus = application

application.register("clipboard", ClipboardController)
application.register("crowd", CrowdController)
application.register("dropdown", DropdownController)
application.register("autosubmit", AutosubmitController)
application.register("checklist", ChecklistController)
application.register("confirm", ConfirmController)
application.register("flash", FlashController)
application.register("grouped", GroupedController)
application.register("hidden-projects", HiddenProjectsController)
application.register("invite", InviteController)
application.register("modal", ModalController)
application.register("quick-add", QuickAddController)
application.register("rich-text-editor", RichTextEditorController)
application.register("sortable", SortableController)
application.register("stuck", StuckController)
application.register("tabs", TabsController)
application.register("tiles", TilesController)
application.register("toggle", ToggleController)

export { application }
