local _, ns = ...

-- All user-facing text. Copy this file to add a language.
local L = {}
ns.L = L

L.TITLE = "Thirst Impression"
L.MAGE_ONLY = "Thirst Impression only runs on mages."

-- Prompt
L.SERVED = "Served %s (%s, %s)."
L.PORTAL = "Portal"
L.WATER = "Water"
L.RATE = "Rate"
L.VIEW = "View"

-- Rate window
L.NO_REVIEWS = "No reviews yet."
L.AVG = "%.1f / 5  (%d review%s)"
L.YOUR_RATING = "Your rating"
L.NOTE = "Note (optional)"
L.SAVE = "Save"
L.DELETE = "Delete my review"
L.CONFIRM = "Click again to delete"
L.SAVED = "Review saved for %s."
L.DELETED = "Review deleted for %s."
L.PICK_STARS = "Pick 1-5 stars first."
L.EDITED = "edited"
L.REVIEWS = "Reviews"

-- Warning
L.LOW_RATING = "Low-rated customer"
L.WARN_CHAT = "|cffff4040Warning:|r %s is rated %.1f (%d review%s)."
L.WARN_LATEST = "Latest note (%s):"
L.CLOSE = "Close"
L.VIEW_REVIEWS = "View reviews"

-- Browser
L.SEARCH = "Search"
L.COL_NAME = "Name"
L.COL_RATING = "Rating"
L.COL_COUNT = "Reviews"
L.COL_UPDATED = "Updated"
L.EMPTY = "No rated customers yet."
L.TAB_CUSTOMERS = "Customers"
L.TAB_PENDING = "To rate (%d)"
L.COL_SERVICE = "Service"
L.COL_PAID = "Paid"
L.COL_WHEN = "When"
L.EMPTY_PENDING = "Everyone you served is rated."
L.PENDING_TIP = "Left-click: rate  |  Right-click: remove"
L.STATS = "Served %d  |  Ports %d  |  Water %d  |  Earned %s"

-- Settings / slash
L.ANYWHERE = "Detect outside capital cities"
L.ANYWHERE_TIP = "Off: services are only detected in capital cities."
L.ANYWHERE_ON = "Detection: anywhere."
L.ANYWHERE_OFF = "Detection: capital cities only."
L.USAGE = "/ti  |  /ti rate <name>  |  /ti stats  |  /ti anywhere  |  /ti minimap  |  /ti debug  |  /ti sim <name>"
L.NEED_NAME = "Name required."
L.TIP_LEFT = "Left-click: open"
L.TIP_RIGHT = "Right-click: settings"
L.TIP_PENDING = "To rate: %d"
L.MINIMAP_ON = "Minimap button shown."
L.MINIMAP_OFF = "Minimap button hidden. /ti minimap to show it."
