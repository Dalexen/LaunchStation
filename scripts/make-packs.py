#!/usr/bin/env python3
"""Writes the two built-in icon packs from one table, so they always cover the same apps.

Each line: name | bundle IDs | glyph | background | glyph color | material | background for the skeuomorphic pack, if different
Glyphs are the SVG files in Resources/IconPacks/Glyphs. Run this after changing the table.
"""
import json, os

APPLE = """
App Store|com.apple.AppStore|store|#1FB6FF #0A6CF5||gloss
Safari|com.apple.Safari|compass|#4FC3FF #0A6CF5|#FFFFFF|metal|#D9DDE2 #9AA1AA
Mail|com.apple.mail|envelope|#4FB8FF #0A64F0||paper|#7CC0F0 #2A70C8
Messages|com.apple.MobileSMS|bubble|#6BE36F #1FB83A||gloss
FaceTime|com.apple.FaceTime|camera-video|#6BE36F #1FB83A||glass
Photos|com.apple.Photos|petals|#FFFFFF #F1F1F4||paper
Notes|com.apple.Notes|notes|#FFFFFF #F6F6F2||paper|#FFF7C2 #F6E58A
Reminders|com.apple.reminders|checklist|#FFFFFF #F1F1F4||paper
Calendar|com.apple.iCal|calendar|#FFFFFF #F4F4F6||paper
Contacts|com.apple.AddressBook|contacts|#C9A27A #9C7348|#FFF6E8|leather|#A8743F #6E4520
Maps|com.apple.Maps|map|#BFE6A8||paper
Music|com.apple.Music, com.apple.automator.Music|notes-music|#FF5C74 #F9243F||gloss
Podcasts|com.apple.podcasts|podcast|#D66BFF #8A2BE2||metal
TV|com.apple.TV|tv|#3A3A3E #161618||glass
News|com.apple.news|newspaper|#FF6078 #F0203C||paper|#E8586B #B3202F
Books|com.apple.iBooksX|book-open|#FFA733 #F57C00||wood|#B9783F #7A4A20
Stocks|com.apple.stocks|chart-line|#2C2C2E #101012|#4CD964|glass
Weather|com.apple.weather|sun-cloud|#4DA8F5 #1C6FD6||glass
Clock|com.apple.clock|clock|#2C2C2E #101012||metal|#8E9299 #4C4F55
Calculator|com.apple.calculator|calculator|#3A3A3E #1C1C1E|#EDEDF0|metal|#6E7278 #35383C
Photo Booth|com.apple.PhotoBooth|photo-strip|#F0524B #B3211D||linen|#B8322D #6E1210
Find My|com.apple.findmy|radar|#5BE584 #22B14C||gloss
Home|com.apple.Home|house|#FFB340 #FF8A00||wood|#C98B4A #8A5524
Shortcuts|com.apple.shortcuts|tiles-stack|#FF5E8A #5B4BE8||gloss
Voice Memos|com.apple.VoiceMemos|waveform|#2C2C2E #101012|#FF453A|metal|#54575C #2A2C2F
Preview|com.apple.Preview|picture-loupe|#5CB8FF #1E7BE0||paper
TextEdit|com.apple.TextEdit|page-pencil|#8FA3B8 #5E7389||paper|#B5BCC4 #7E8791
QuickTime Player|com.apple.QuickTimePlayerX|ring-play|#3C8DFF #1450C8||glass
Chess|com.apple.Chess|chess|#8B6B4C #5B4028|#F6E8CF|wood|#A46C3A #5E381A
Dictionary|com.apple.Dictionary|book|#C8402F #8E2018|#FFF3E0|leather
Stickies|com.apple.Stickies|stickies|#F2F2F5 #DADADF||linen|#8D7B63 #5C4E3C
Font Book|com.apple.FontBook|type|#5A5A60 #2E2E33||leather|#4A5A78 #28334A
Freeform|com.apple.freeform|scribble|#FFFFFF #EDEDF2|#2F7BFF|paper
Journal|com.apple.journal|journal|#8E7BFF #5A3FE0||leather|#6B4FA0 #3C2866
Passwords|com.apple.Passwords|keys|#FFFFFF #EDEDF2||metal|#D5D9DE #9298A0
Phone|com.apple.mobilephone|phone|#6BE36F #1FB83A||gloss
Tips|com.apple.helpviewer, com.apple.tips|bulb|#FFD84D #FFB000||gloss
Siri|com.apple.siri.launcher, com.apple.campo|orb|#3A2F6B #15122E||glass
Time Machine|com.apple.backup.launcher|time-back|#2FA88F #0F6B5B||metal|#5F9E90 #2C5E53
System Settings|com.apple.systempreferences|gear|#9A9AA2 #5E5E66|#F2F2F5|metal
Automator|com.apple.Automator|robot|#A7ADB6 #6B717B||metal
Image Capture|com.apple.Image_Capture|camera|#5AC8FA #2A8FD0||leather|#4A4D52 #232528
Games|com.apple.games|gamepad|#4F8DFF #7A3FF2||gloss
Image Playground|com.apple.GenerativePlaygroundApp|picture-spark|#FF8A5C #C643E8||gloss
iPhone Mirroring|com.apple.ScreenContinuity|phone-mirror|#6E7BFF #3A3FD0||glass
Mission Control|com.apple.exposelauncher|windows|#5B6EE8 #2B2F86||glass
Apps|com.apple.apps.launcher|grid|#8FA0B5 #55647A||metal
Activity Monitor|com.apple.ActivityMonitor|pulse|#D8DADF #A5A9B0||metal
Terminal|com.apple.Terminal|prompt|#3A3A3E #111113||glass
Console|com.apple.Console|log|#4A4E57 #22252B||metal
Disk Utility|com.apple.DiskUtility|drive|#8592A6 #4F5B6E||metal
Migration Assistant|com.apple.MigrateAssistant|transfer|#5AC8FA #0A84FF||gloss
Screenshot|com.apple.screenshot.launcher|crop|#6E6E76 #3A3A40||metal
Screen Sharing|com.apple.ScreenSharing|displays|#4FB8FF #0A64F0||glass
Script Editor|com.apple.ScriptEditor2|scroll|#C9A46A #94703A|#FFF8E7|paper
System Information|com.apple.SystemProfiler|chip|#4F9E78 #1F6B48||metal
Digital Color Meter|com.apple.DigitalColorMeter|dropper|#6E6E76 #3A3A40||metal
ColorSync Utility|com.apple.ColorSyncUtility|color-circles|#FFFFFF #EDEDF2||paper
Grapher|com.apple.grapher|curve|#FFFFFF #EDEDF2|#5A5A60|paper
Magnifier|com.apple.Magnifier|loupe|#3A3A3E #161618|#FFD60A|glass
Print Center|com.apple.printcenter|printer|#7D8CA3 #4C5A70||metal
VoiceOver Utility|com.apple.VoiceOverUtility|accessibility|#4FA3FF #0A5FE0||gloss
Audio MIDI Setup|com.apple.audio.AudioMIDISetup|piano|#9BA3AE #5F6772||wood|#8A5A34 #4E2F18
AirPort Utility|com.apple.airport.airportutility|antenna|#4FB8FF #0A64F0||gloss
Bluetooth File Exchange|com.apple.BluetoothFileExchange|bluetooth|#3C8DFF #0A4FD0||gloss
Keynote|com.apple.iWork.Keynote, com.apple.Keynote|podium|#42A5FF #0B66E0||wood|#5C86B8 #2B4A75
Numbers|com.apple.iWork.Numbers, com.apple.Numbers|bars|#5BE584 #1FA83E||gloss
Pages|com.apple.iWork.Pages, com.apple.Pages|pen|#FFB340 #F57C00||leather|#C77A2C #84480F
Final Cut Pro|com.apple.FinalCut, com.apple.FinalCutApp, com.apple.FinalCutTrial|clapper|#4A4A52 #1A1A1E||metal
Logic Pro|com.apple.logic10, com.apple.mobilelogic|knob|#5A5A62 #1F1F24||metal
Xcode|com.apple.dt.Xcode|hammer|#38A3FF #0A54D8||metal|#5E9BD6 #24528A
iMovie|com.apple.iMovieApp|star-clapper|#A66BFF #6A2BE0||gloss
GarageBand|com.apple.garageband10|guitar|#FF8A4C #E0461A||wood|#8A4B22 #4A230C
TestFlight|com.apple.TestFlight|propeller|#4FC3FF #0A7BF5||glass
Apple Developer|developer.apple.wwdc-Release|star|#3A3A3E #111113|#5AC8FA|gloss
Transporter|com.apple.TransporterApp|truck|#5AA0FF #2457D0||gloss
Apple Configurator|com.apple.configurator.ui|equalizer|#8E8E96 #55555C||metal
Icon Composer|com.apple.IconComposer|layers|#FF9F5C #F0487A||gloss
Shazam|com.shazam.mac.Shazam|wave-s|#2FA5FF #0A5FE8||gloss
LaunchStation|com.launchstation.LaunchStation|rocket|#FF7340 #E63829||gloss
"""

# Popular apps from the Mac App Store's free chart and Homebrew's yearly install counts, December 2026.
OTHERS = """
Google Chrome|com.google.Chrome*|browser-wheel|#FFFFFF #EDEDF0||metal|#E3E6EA #A9AFB8
Chromium|org.chromium.Chromium, org.chromium.Thorium|browser-wheel-blue|#FFFFFF #EDEDF0||metal|#E3E6EA #A9AFB8
Firefox|org.mozilla.firefox*, org.mozilla.nightly|fox-tail|#3B2A86 #1B1247||glass
Brave|com.brave.Browser*|lion|#FF7A3D #E8401C||leather|#D9602C #93300E
Microsoft Edge|com.microsoft.edgemac*|wave-globe|#FFFFFF #EAF2F6||gloss|#2A5F86 #123248
Arc|company.thebrowser.Browser|arch|#5B4BE8 #2E1FA8||gloss
Opera|com.operasoftware.Opera*|letter-o|#FF4B55 #C8102E||gloss
Vivaldi|com.vivaldi.Vivaldi*|letter-v|#F0484B #B51E22||gloss
DuckDuckGo|com.duckduckgo.macos.browser, com.duckduckgo.mobile.ios|duck|#F0704C #D0401C|#DE5833|gloss|#F2845F #A93A18
Tor Browser|org.torproject.torbrowser|onion|#9A5FD0 #5B2A8C||gloss
Zen|app.zen-browser.zen, org.mozilla.com.zen.browser|rings|#F4EFE6 #DDD5C6|#2E2E33|paper
Thunderbird|org.mozilla.thunderbird*|envelope-bird|#FFFFFF #E6EEF8||paper
Visual Studio Code|com.microsoft.VSCode*, com.vscodium*|code-fold|#3FB0F5 #0A6CC0||glass
Cursor|com.todesktop.230313mzl4w4u92|cursor-cube|#2E2E33 #0E0E10|#F2F2F5|metal|#6A6D73 #2B2D31
Zed|dev.zed.Zed*|letter-z|#3C7BFF #1B3FC0||metal|#4F78C8 #20396E
Sublime Text|com.sublimetext.*|blocks-slant|#5A5A62 #2A2A2F|#FF9800|metal
IntelliJ IDEA|com.jetbrains.intellij*|ide-i|#FF6B4A #7A3FF2||gloss
PyCharm|com.jetbrains.pycharm*|ide-p|#3BEA62 #0FB5C8||gloss
WebStorm|com.jetbrains.WebStorm*|ide-w|#22D3EE #2563EB||gloss
Android Studio|com.google.android.studio*|droid|#4FD18B #1F8F54||gloss
Docker|com.docker.docker, com.electron.dockerdesktop|containers|#38A0FF #0F5FD8||glass
OrbStack|dev.kdrag0n.MacVirt|orbit|#8E6BFF #4A25C8||glass
Postman|com.postmanlabs.mac|postbox|#FF8A4C #F0541E||metal|#D9713C #96390F
GitHub Desktop|com.github.GitHubClient|branch|#8E5BD8 #54269C||gloss
iTerm|com.googlecode.iterm2*|prompt-window|#D5D7DC #9DA1A9||metal
Ghostty|com.mitchellh.ghostty*|ghost|#4A6CF7 #2438B0||glass
Warp|dev.warp.Warp-*|warp-tiles|#3A3A40 #121214|#5CE1E6|glass
kitty|net.kovidgoyal.kitty|cat|#C98A5A #8A5228|#FFF1E0|leather
WezTerm|com.github.wez.wezterm|wez|#5F6CF0 #2B2F9C||metal|#5A63B8 #262B66
DBeaver|org.jkiss.dbeaver.core.product|beaver|#A9744C #6A4022|#F6E3CC|wood
TablePlus|com.tinyapp.TablePlus|table|#FFB13D #F07A12||gloss
MongoDB Compass|com.mongodb.compass|leaf|#1FA85A #0B5C34||leather|#2D7A4C #10402A
Wireshark|org.wireshark.Wireshark|shark-fin|#3F8CFF #1747B8||glass
Claude|com.anthropic.claudefordesktop|burst|#E08A68 #C8603C|#FFF7F0|paper|#D98B6C #B05A3A
ChatGPT|com.openai.chat, com.openai.codex|knot|#FFFFFF #EDEDF0|#1C1C1E|metal|#DDE0E4 #9EA4AC
Gemini|com.google.GeminiMacOS|spark|#5C9BFF #8A5CF0||glass
Ollama|com.electron.ollama|llama|#FFFFFF #E8E8EC|#1C1C1E|paper
LM Studio|ai.elementlabs.lmstudio|stack-lines|#7A6BFF #4A2FD8||metal|#7269C8 #38307E
Slack|com.tinyspeck.slackmacgap|hash-color|#FFFFFF #F0F0F3||linen|#6A3A6E #38163C
Discord|com.hnc.Discord*|controller-face|#7A85FF #4752E0||gloss
Zoom|us.zoom.xos|camera-video|#4F9BFF #0B5CFF||glass
Microsoft Teams|com.microsoft.teams*|people-bubble|#7B83EB #4B53BC||gloss
Webex|Cisco-Systems.Spark|ball-wave|#3A3A40 #121214|#4CD9A0|glass
WhatsApp|net.whatsapp.WhatsApp|bubble-phone|#5EEB78 #12B347||gloss
Telegram|ru.keepcoder.Telegram, com.tdesktop.Telegram|paper-plane|#4FC1F5 #1C8FD8||gloss
Signal|org.whispersystems.signal-desktop|bubble-dots|#5A8CFF #2C5BE0||gloss
WeChat|com.tencent.xinWeChat|two-bubbles|#5BE07A #0FB04A||gloss
Microsoft Word|com.microsoft.Word|doc-w|#4A9BF0 #1650B0||paper|#3F78C0 #173F80
Microsoft Excel|com.microsoft.Excel|doc-x|#3CC47C #0F7040||paper|#3A9A68 #0F5030
Microsoft PowerPoint|com.microsoft.Powerpoint|doc-p|#FF8A5C #C83C18||paper|#D96A42 #8E2C10
Microsoft Outlook|com.microsoft.Outlook|doc-o|#4FB3F7 #0A5FC0||paper|#3F82C4 #143F78
Microsoft OneNote|com.microsoft.onenote.mac|doc-n|#B86BE0 #7A2BA8||leather|#8A4AAA #4C1F66
OneDrive|com.microsoft.OneDrive*|cloud|#4FB0FF #0A5CD0||gloss
Windows App|com.microsoft.rdc.macos|remote-window|#4F8CFF #5A3FE0||glass
Google Drive|com.google.drivefs|triangle-tri|#FFFFFF #EDEDF0||metal|#E3E6EA #A9AFB8
Dropbox|com.getdropbox.dropbox|open-box|#3F8CFF #0A50E8||wood|#5A86C0 #274A7C
Notion|notion.id|page-n|#FFFFFF #EAEAED|#1C1C1E|paper
Obsidian|md.obsidian|gem|#4A3A7A #1E1638|#A98BFF|glass
Evernote|com.evernote.Evernote|elephant|#3FD06A #0A9A3C||leather|#4C9A5C #1F5A2E
Todoist|com.todoist.mac.Todoist|ticks|#F2675A #D0382C||paper|#D95F52 #962A20
Things|com.culturedcode.ThingsMac|checkbox|#5AA8FF #1F6FE8||metal|#7FA6D0 #3A628F
Bear|net.shinyfrog.bear|bear|#F2584A #C02A20||leather|#B8483C #702018
Craft|com.lukilabs.lukiapp|craft-shapes|#5C8CFF #C04CE0||paper|#7F86D8 #4A3F9A
Goodnotes|com.goodnotesapp.x|notebook-pen|#4FC8E8 #1488B8||leather|#3F90A8 #16495A
Anki|net.ankiweb.anki, net.ankiweb.dtop|cards-star|#5A6472 #2C343F||linen
Zotero|org.zotero.zotero|library-z|#E05A5A #A82424||wood|#8A4A30 #4C2212
Grammarly|com.grammarly.ProjectLlama, com.grammarly.safari.extension|quill|#2FD0A0 #0A8A66||paper|#3FA888 #14614A
Adobe Acrobat|com.adobe.Reader, com.adobe.Acrobat.Pro|pdf|#F05A4A #B81A10||paper|#C8483A #7E150C
PDFgear|com.pdfeditor.pdfeditormac|gear-page|#FF7A5C #E03A3A||paper|#D0684C #8A2A20
LibreOffice|org.libreoffice.script|office-page|#4FC06A #1A8038||paper|#4F9A62 #1F5A30
Spotify|com.spotify.client|sound-arcs|#2C2C2E #0E0E10|#1ED760|glass
VLC|org.videolan.vlc|cone|#FFFFFF #EDEDF0||metal|#C9CDD3 #848A93
IINA|com.colliderli.iina|play-frame|#5A6CF0 #2A2F9C||glass
Plex|tv.plex.desktop, tv.plex.plexamp|chevron|#3A3A40 #161618|#FFB81C|glass
OBS|com.obsproject.obs-studio|lens-fan|#4A4A52 #1A1A1E|#EDEDF0|metal
HandBrake|fr.handbrake.HandBrake|pineapple|#5FB0C8 #2A6E86||glass
Audacity|org.audacityteam.audacity*|headphones-wave|#3F6CE0 #1A2F8C|#FFC93C|gloss
djay|com.algoriddim.djay-iphone-free, com.algoriddim.djay-pro-mac|turntable|#F2F2F5 #D2D2D8||metal
DaVinci Resolve|com.blackmagic-design.DaVinciResolve*|color-drops|#3A3F4A #14171D||glass
CapCut|com.lemon.lvoverseas|cut|#FFFFFF #EAEAED|#111113|metal|#DDE0E4 #9EA4AC
Canva|com.canva.canvaeditor, com.canva.CanvaDesktop|palette|#22C8D8 #7A3FF2||paper|#3FB0B8 #5A3FA8
Figma|com.figma.Desktop|vector-pills|#3A3A40 #161618||linen
Sketch|com.bohemiancoding.sketch3|diamond|#FFFFFF #F2EEE4||paper|#D8CDB8 #A5967A
Blender|org.blenderfoundation.blender|monkey-axis|#F59A3C #D8640A||gloss
GIMP|org.gimp.gimp*|brush|#A08A74 #5F4C3A|#5A3F2A|wood
Inkscape|org.inkscape.Inkscape|mountain-ink|#D5DDE5 #9AA6B2|#1E2329|paper
Photoshop|com.adobe.Photoshop|duo-ps|#0F3A5C #061A2C|#4FB8FF|metal|#1F5078 #0A2238
Illustrator|com.adobe.illustrator|bezier|#5A3408 #2A1602|#FFA51F|leather|#7A4A14 #3A2006
Lightroom|com.adobe.mas.lightroomCC, com.adobe.LightroomClassicCC7, com.adobe.lightroomCC|aperture|#0F3F5C #061C2A|#7FD0FF|glass
Premiere Pro|com.adobe.PremierePro*|film-strip|#33105C #16052C|#C99BFF|metal|#4A2478 #1F0A38
Creative Cloud|com.adobe.acc.AdobeCreativeCloud|cloud-loop|#FF5A4A #C8149A||gloss
Kindle|com.amazon.Lassen, com.amazon.Kindle|ereader|#4FB0E8 #1C6CB0||leather|#6A4A30 #38220F
Prime Video|com.amazon.aiv.AIVApp|play-smile|#2FA0FF #0A50C8||glass
Steam|com.valvesoftware.steam|valve|#2A5C8C #0E2238||metal|#4A6A88 #1B2C40
Epic Games Launcher|com.epicgames.EpicGamesLauncher|shield-e|#3A3A40 #121214||metal
Minecraft|com.mojang.minecraftlauncher|grass-block|#7CC4F0 #3F8CC8||glass|#6A9CC0 #2F5A80
Roblox|com.roblox.RobloxPlayer, com.Roblox.Roblox|tilted-square|#4A4A52 #1A1A1E||metal
Battle.net|net.battle.app, net.battle.net.app|swirl|#1F7BE0 #0A2E70||glass
Unity Hub|com.unity3d.unityhub|cube-frame|#4A4A52 #18181B||metal
Godot|org.godotengine.godot|robot-round|#FFFFFF #E4EAF0|#478CBF|metal|#C8D2DC #8494A4
Modrinth|ModrinthApp|m-crest|#2FD07A #0F8A48||gloss
1Password|com.1password.1password, com.1password.safari|keyhole|#4F9BFF #0F50D0||metal|#6F94C4 #2C4F80
Bitwarden|com.bitwarden.desktop|shield|#4F86F0 #1747B0||metal|#5A7FC0 #203F78
NordVPN|com.nordvpn.macos, com.nordvpn.NordVPN|mountains|#5A8CFF #2F50E8||glass
Proton VPN|ch.protonvpn.mac|shield-play|#8E6BFF #3FD0B0||gloss
Tailscale|io.tailscale.ipn.macsys, io.tailscale.ipn.macos|dots-mesh|#4A4A52 #1A1A1E||metal
Cloudflare WARP|com.cloudflare.1dot1dot1dot1.macos|wave-shield|#FF9A4C #F0601A||gloss
Raycast|com.raycast.macos|ray|#FF7A70 #E8302C||glass
Alfred|com.runningwithcrayons.Alfred|hat|#8E5BC8 #4C2480|#F6ECFF|leather|#6A4090 #351A50
Rectangle|com.knollsoft.Rectangle*|snap-window|#5AA0E8 #2A5CA8||glass
The Unarchiver|cx.c3.theunarchiver|box-open|#D8A05A #9C6424|#FFF3DE|wood
Keka|com.aone.keka|zip|#5BC8E8 #1F86B0||leather|#4F8CA0 #1F4A5A
AppCleaner|net.freemacsoft.AppCleaner|trash-app|#5AC8D8 #1F8CA0||metal|#8AA8B0 #45626A
CleanMyMac|com.macpaw.CleanMyMac*|sweeper|#FF7AB0 #B43FD8||gloss
Transmission|org.m0k.transmission|gearshift|#E8605A #A82420||metal|#9A4A46 #4E1A18
qBittorrent|org.qbittorrent.qBittorrent|down-q|#5AA0F0 #1F50A8||gloss
UTM|com.utmapp.UTM|window-play|#4F7FF0 #1F3FA8||glass
Parallels Desktop|com.parallels.desktop.console|parallel-bars|#FFFFFF #EDEDF0||metal|#DDE0E4 #9EA4AC
Stats|eu.exelban.Stats|gauge|#4FC890 #14805A||metal|#5F9A80 #1F5040
Amphetamine|com.if.Amphetamine|pill|#5AC8E8 #1F80C0||gloss
TeamViewer|com.teamviewer.TeamViewer|arrows-lr|#4F9BFF #0A50D8||gloss
AnyDesk|com.philandro.anydesk|diamonds-red|#FF5A5A #D01F2C||gloss
BetterDisplay|pro.betterdisplay.BetterDisplay|display-dial|#4F6CE0 #1F2F90||glass
Etcher|io.balena.etcher|cube-flash|#4FD890 #129A5A||gloss
calibre|net.kovidgoyal.calibre|calibre-books|#F6EBD6 #DCC9A4||wood|#A87444 #643E1C
"""

def rows(table):
    for line in table.strip().splitlines():
        cell = [part.strip() for part in line.split("|")] + ["", ""]
        yield cell[0], [i.strip() for i in cell[1].split(",")], cell[2], cell[3].split(), cell[4] or "#FFFFFF", cell[5] or "gloss", cell[6].split()

def main():
    os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Resources", "IconPacks"))
    apps = [row for table in (APPLE, OTHERS) for row in rows(table)]
    ids = [i.lower() for row in apps for i in row[1]]
    assert len(ids) == len(set(ids)), "listed twice: %s" % {i for i in ids if ids.count(i) > 1}
    for row in apps:
        assert os.path.exists("Glyphs/%s.svg" % row[2]), row
    packs = [
        ("Flat", "com.launchstation.flat", "flat", "Plain colors and simple shapes, without glass. Matches the Sequoia theme."),
        ("Skeuomorphic", "com.launchstation.skeuomorphic", "skeuomorphic", "Leather, wood, metal and gloss. Matches the Lion theme."),
    ]
    for name, pack_id, style, about in packs:
        icons = []
        for title, bundle_ids, glyph, background, color, material, solid in apps:
            icon = {"names": [title], "apps": bundle_ids, "glyph": glyph, "background": background, "color": color}
            if style == "skeuomorphic":
                icon.update(background=solid or background, material=material)
            icons.append(json.dumps(icon, ensure_ascii=False))
        head = {"format": 1, "id": pack_id, "name": name, "author": "LaunchStation", "about": about, "style": style, "others": "restyle"}
        text = json.dumps(head, ensure_ascii=False, indent=2)[:-2] + ',\n  "icons": [\n    ' + ",\n    ".join(icons) + "\n  ]\n}\n"
        json.loads(text)
        os.makedirs(name + ".iconpack", exist_ok=True)
        with open(name + ".iconpack/pack.json", "w", encoding="utf-8") as file:
            file.write(text)
    print(len(list(rows(APPLE))), "from Apple,", len(list(rows(OTHERS))), "from others")

main()
