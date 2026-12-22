// The static home page's JavaScript: the same controllers the app uses, and
// only the three this page needs. See script/build-site.
import { Application } from "@hotwired/stimulus"

import CrowdController from "../app/javascript/controllers/crowd_controller"
import DropdownController from "../app/javascript/controllers/dropdown_controller"
import InviteController from "../app/javascript/controllers/invite_controller"

const application = Application.start()
application.register("crowd", CrowdController)
application.register("dropdown", DropdownController)
application.register("invite", InviteController)
