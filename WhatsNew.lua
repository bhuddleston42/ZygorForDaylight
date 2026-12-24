-- Generated from CHANGELOG.md by tools/release-notes.cjs --write.
local addon, ns = ...
local notes = {
    {"version", "0.2.1"},
    {"heading", "New"},
    {"item", "Open What's New in settings to read recent changes in game."},
    {"heading", "Fixed"},
    {"item", "The menu button opens Zygor settings while the guide is docked."},
    {"item", "Closing Zygor now restores missing steps when you return to another docked guide. Your progress and scroll position stay intact."},
    {"version", "0.2.0"},
    {"item", "Zygor’s action buttons sit beside the heading, leaving more room for guide steps and quests. They appear on the left when space allows. Drag the bar to place it yourself."},
    {"item", "Each docked guide tab keeps its close button visible."},
    {"item", "End-of-guide feedback gets more room. Scroll over the viewer or the Zygor heading to reach Submit on shorter trackers."},
    {"item", "The guide picker recognizes Guide Steward’s built-in Daylight dock. The two addons coordinate which guide and arrow you see during a trip."},
}
function ns.ShowWhatsNew()
    LibStub("StewardProfiles-1.0"):ShowNews(addon, "Zygor for Daylight", notes)
end
