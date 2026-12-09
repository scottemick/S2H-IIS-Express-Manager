COMPANY BRANDING

Edit branding.json beside the application to change its displayed name, short
brand name, author line and accent colors. Changes apply at the next launch.
The About window retains Scott Emick (S2H) and the MIT license attribution.

Put branding media in the Branding folder beside the executable:
  app.ico       Optional company icon.
  splash.png    A PNG/JPG/JPEG/BMP image, preferably 16:9 (for example 1536x864).
  splash.mp4    An optional short muted video. M4V and WMV are also accepted.

The app prefers a video when both video and image are present. An image becomes
the video's fallback. A 5-10 second video is recommended. It loops only while
the initial connection is in progress; the app never waits for the clip to end.
Video decoding uses the installed Windows codecs. If it cannot play, the app
uses the image or its default background. No media is loaded from the network.

Other filenames also work: set IconFile, SplashFile or FallbackImage in
branding.json to a filename within this Branding folder. Without an explicit
filename, splash.* is preferred, then another supported file by name.
Folders, URLs, shares, shortcuts and executable files are not accepted as media.

UseBuiltInArtwork / UseBuiltInIcon retain the S2H Foldspace defaults when true.
With both false and no company media, the app uses a neutral background/icon.
Supply a separate local branding profile and media on each installed computer.
The installer preserves existing branding settings and company media.

To refresh an existing Windows taskbar pin after changing its icon, pin the app
to Start first, then pin that Start entry to the taskbar.
