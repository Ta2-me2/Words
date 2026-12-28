-- Lays out the window of a mounted, writable disk image; Finder keeps the result
-- in the image's .DS_Store. The places of the icons go with background.mjs.
on run {volumeName}
	with timeout of 30 seconds
		tell application "Finder"
			open disk volumeName
			delay 1
			set imageWindow to container window of disk volumeName
			set current view of imageWindow to icon view
			set toolbar visible of imageWindow to false
			set statusbar visible of imageWindow to false
			set pathbar visible of imageWindow to false
			-- 660 × 400 for the picture, and the title bar above it.
			set bounds of imageWindow to {200, 140, 860, 572}

			-- Through a variable: asked for in place, Finder refuses the picture (-10006).
			set viewOptions to icon view options of imageWindow
			set arrangement of viewOptions to not arranged
			set icon size of viewOptions to 128
			set text size of viewOptions to 13
			set background picture of viewOptions to file ".background:background.tiff" of disk volumeName

			set position of item "Words.app" of disk volumeName to {150, 214}
			set position of item "Applications" of disk volumeName to {510, 214}
			update disk volumeName without registering applications
			delay 1
			close imageWindow
		end tell
	end timeout
end run
