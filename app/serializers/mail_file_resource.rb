# A file of an email being written. `signed`: for whoever may put it back in the
# editor. `picture_url`: of what the text can show (`Mailboxes::Markup`).
class MailFileResource
  def initialize(file, signed: true)
    @file = file
    @signed = signed
  end

  def as_json(*)
    picture = Mailboxes::OutgoingEmail::PICTURES.include?(@file.content_type)
    {
      filename: @file.filename.to_s, byte_size: @file.byte_size, signed_id: @signed ? @file.signed_id : nil,
      picture_url: picture ? Rails.application.routes.url_helpers.rails_blob_path(@file, disposition: "inline", only_path: true) : nil
    }
  end
end
