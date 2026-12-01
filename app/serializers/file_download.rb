# A FILE, AS THE API HANDS IT OVER (2026-10-13, Michael's spec « télécharger
# les fichiers des recordings Upload »).
#
# An agent copying a project's Docs & Files into another Semisto tool (Designer
# imports from an HTTPS URL) had the title and nothing else: no byte travelled
# out through a token. This block gives each file its metadata AND a signed,
# expiring ActiveStorage URL that another server can fetch without a session or
# a token — the URL is the credential, so it is short-lived.
#
# Written once: Upload recordings (`file`), rich-text attachments (`attachments`)
# and the vault tree all render the same hash, so a client parses one shape.
#
# Who may receive it is decided upstream: RecordingResource only ever serializes
# recordings resolved through `visible_recordings` / `openable_recordings`, the
# same reading rules as the screen.
module FileDownload
  # Long enough for an agent to list a folder tree and then fetch every file,
  # short enough that a leaked URL stops working the same morning.
  TTL = 30.minutes

  module_function

  def payload(blob, now: Time.current)
    expires_at = now + TTL
    {
      filename: blob.filename.to_s,
      content_type: blob.content_type,
      byte_size: blob.byte_size,
      # ActiveStorage's base64 MD5 — what `curl … | openssl md5 -binary | base64` prints.
      checksum: blob.checksum,
      download_url: url(blob, expires_at),
      expires_at: expires_at.iso8601
    }
  end

  # `rails_blob_url` with an expiring signed id: once `expires_at` is past, the
  # signed id no longer verifies and ActiveStorage answers 404. Each follow-up
  # redirect to the storage service is itself signed for a few minutes only.
  #
  # The host comes from the request (`ActiveStorage::SetCurrent` in the API base
  # controller). Outside a request there is no host to build an absolute URL
  # with: the key stays, with nil, rather than inventing one.
  def url(blob, expires_at)
    options = ActiveStorage::Current.url_options
    return nil if options.blank?

    Rails.application.routes.url_helpers.rails_blob_url(blob, expires_at: expires_at, disposition: "attachment", **options)
  end
end
