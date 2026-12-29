# Optional Snapquill sharing service

Run this server on a host you control if you want to share PNGs, MP4s or GIFs by link. No service is contacted on installation. The app asks before every upload.

## Set up

1. From this directory use Go 1.22 or later to run `go test ./...` and `go build -o /tmp/snapquill-share .`. Install the binary under a dedicated service account.
2. Set `SNAPQUILL_DIR` to an absolute, private, persistent data directory with enough free space. Keep this directory outside any public web root. Set `SNAPQUILL_TOKEN` to a random secret of at least 32 characters, for example the output of `openssl rand -hex 32`. Store the token in the service's secret manager.
3. Start the server with both environment variables set. It listens on 127.0.0.1 port 8412. Proxy a dedicated HTTPS hostname to this address. Forward Authorization and Range headers. Allow a maximum request body of 1 GiB or set a smaller limit. Disable caching and path logging for shared links. Apply request rate limits and monitor storage.
4. In **Settings → Sharing**, enter the HTTPS origin without a path and the matching upload token. Click **Save Connection** to store the token in the Mac's Keychain. Use **Copy Share Link** on a preview or in History.

## Behavior

The server accepts a raw image/png, image/gif or video/mp4 request body on `POST /upload` with a Bearer token. It returns HTTP 201 and a random filename. The app copies the corresponding `/s/<filename>` link. Anyone with that link can read the file. Only give the upload token to trusted clients.

Links expire seven days after upload. The server checks expiry on every request and removes expired files at startup and hourly. To revoke one immediately, remove that exact file in the data directory. Disconnecting the app removes the current token from Keychain. To revoke upload credentials, rotate the server token and restart the service.
