Write the git commit message for this diff.

```diff
diff --git a/compose.yaml b/compose.yaml
index f00ef14..f11840b 100644
--- a/compose.yaml
+++ b/compose.yaml
@@ -109,7 +109,8 @@ services:
     networks:
       - ai_network
     ports:
-      - "3001:3001"
+      # Host port moved off 3001 - that's Docusaurus's default static-build port.
+      - "3200:3001"
 
     # Needed for the Puppeteer/Chromium sandbox AnythingLLM's link-scraping
     # agent skill uses. Unlike ollama/open-webui, this widens the container's
```
