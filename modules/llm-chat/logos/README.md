Provider logos for Open WebUI's model picker, set by `scripts/open-webui-logos.py`.

From [@lobehub/icons-static-png](https://www.npmjs.com/package/@lobehub/icons-static-png)
2.13.0 (MIT), `light/<provider>-color.png`, resized to 128×128. The logos are the
providers' trademarks.

To add a provider: fetch `https://cdn.jsdelivr.net/npm/@lobehub/icons-static-png@2.13.0/light/<name>-color.png`,
resize (`magick in.png -resize 128x128 -strip PNG32:<name>.png`) and add its API
hostname to `LOGOS` in the script.
