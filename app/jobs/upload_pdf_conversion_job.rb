# Replaces a Word file by its PDF; the .docx stays in the versions (Upload#replace_with!).
class UploadPdfConversionJob < ApplicationJob
  queue_as :default
  # LibreOffice is heavy for the server: one at a time, whatever the file.
  limits_concurrency to: 1, key: "office_to_pdf", duration: 5.minutes
  discard_on ActiveJob::DeserializationError

  def perform(upload, blob, author)
    return unless upload.file.attached? && upload.file.blob == blob

    bytes = blob.open { |file| OfficeToPdf.convert(file.path) }
    pdf = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(bytes), content_type: "application/pdf",
                                                 filename: Upload.pdf_name(blob.filename.to_s))
    pdf.purge_later unless swap(upload, blob, pdf, author)
  rescue StandardError => e
    Rails.error.report(e, context: { upload_id: upload.id }, handled: true)
    # The .docx is untouched; the page says so and offers to try again.
    upload.update_columns(pdf_conversion_requested_at: nil, pdf_conversion_failed_at: Time.current) if upload.reload.file.blob == blob
  end

  private

  # False when someone replaced the file while it was being converted: their version stays.
  def swap(upload, blob, pdf, author)
    upload.with_lock do
      next false unless upload.file.blob == blob

      upload.replace_with!(pdf, author: author)
      recording = upload.recording
      recording.update!(title: Upload.pdf_name(recording.title)) if recording.title.to_s.match?(Upload::WORD_EXTENSION)
      recording.touch
      recording.record_event!(actor: author, action: "new_version")
      true
    end
  end
end
