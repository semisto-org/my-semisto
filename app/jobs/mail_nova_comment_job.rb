# Nova answers a comment that calls her. Her comment is already there, waiting.
class MailNovaCommentJob < ApplicationJob
  discard_on ActiveJob::DeserializationError

  def perform(comment, question)
    return if comment.thinking_since.nil?

    MailNova::Answering.new(comment, question: question).call
  rescue StandardError => e
    comment.answer!(I18n.t("mail_nova.failed")) if MailComment.exists?(comment.id)
    Rails.error.report(e, handled: true, context: { source: "MailNovaCommentJob" })
  end
end
