-- CraftWatch: minimap button (LibDBIcon). Left-click: reply window. Right-click: saved messages.

local _, ns = ...

local ICON = "Interface\\Icons\\Trade_LeatherWorking"
local launcher

local function Tooltip(tt)
  tt:AddLine("CraftWatch")
  local unread = ns.UnreadCount()
  if ns.db.settings.paused then
    tt:AddLine("Paused: chat is not being watched", 1, 0.4, 0.4)
  elseif ns.IsQuiet() then
    tt:AddLine(ns.db.settings.quiet and "Quiet: collecting requests without sound or popup"
      or "Quiet in instances: collecting requests without sound or popup", 0.5, 0.75, 1)
  else
    tt:AddLine(string.format("Watching %d tagged recipe%s", ns.WatchCount(), ns.WatchCount() == 1 and "" or "s"), 1, 1, 1)
  end
  if unread > 0 then tt:AddLine(string.format("%d conversation%s waiting", unread, unread == 1 and "" or "s"), 1, 0.5, 1) end
  tt:AddLine(" ")
  tt:AddLine("|cffffd100Left-click|r: open or close the reply window", 0.8, 0.8, 0.8)
  tt:AddLine("|cffffd100Right-click|r: open or close your saved messages", 0.8, 0.8, 0.8)
  tt:AddLine("|cffffd100Shift-click|r: pause or resume watching", 0.8, 0.8, 0.8)
end

function ns.SetupMinimap()
  local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
  local icon = LibStub and LibStub("LibDBIcon-1.0", true)
  if not (LDB and icon) then return end
  launcher = LDB:NewDataObject("CraftWatch", {
    type = "launcher",
    text = "CraftWatch",
    icon = ICON,
    OnClick = function(_, button)
      if IsShiftKeyDown() then
        SlashCmdList.CRAFTWATCH("pause")
      elseif button == "RightButton" then
        ns.ToggleMessages()
      else
        ns.TogglePopup()
      end
    end,
    OnTooltipShow = Tooltip,
  })
  icon:Register("CraftWatch", launcher, ns.db.minimap)
  ns.UpdateMinimap()
end

-- Icon tint: grey while paused, pink when a conversation is waiting, blue-ish when quiet.
-- The colour goes through the data object (iconR/G/B), so LibDBIcon keeps it on resets.
function ns.UpdateMinimap()
  if not launcher then return end
  local r, g, b = 1, 1, 1
  if ns.UnreadCount() > 0 then r, g, b = 1, 0.55, 1
  elseif not ns.db.settings.paused and ns.IsQuiet() then r, g, b = 0.6, 0.8, 1 end
  launcher.iconR, launcher.iconG, launcher.iconB = r, g, b
  local icon = LibStub("LibDBIcon-1.0", true)
  local button = icon and ((icon.GetMinimapButton and icon:GetMinimapButton("CraftWatch"))
    or (icon.objects and icon.objects["CraftWatch"]))
  local tex = button and button.icon
  if tex then
    tex:SetDesaturated(ns.db.settings.paused and true or false)
    tex:SetVertexColor(r, g, b)
  end
end

function ns.SetMinimapShown(show)
  ns.db.minimap.hide = not show
  local icon = LibStub and LibStub("LibDBIcon-1.0", true)
  if not icon then return end
  if show then icon:Show("CraftWatch") else icon:Hide("CraftWatch") end
end
