# What an email written in the Mail space is made of, whether it leaves now or a
# colleague reads it first.
module MailWriting
  extend ActiveSupport::Concern

  class Refused < StandardError
    attr_reader :code, :status

    def initialize(code, status = :unprocessable_content)
      @code = code
      @status = status
      super(code)
    end
  end

  included do
    rescue_from(Refused) { |e| render_error(e.code, e.status) }
  end

  private

  # {to_people, cc_people, subject, body_text, files} as asked. `review`: the one
  # it is written in, whose files come from its author.
  def email(review = nil)
    body = params[:body].to_s.strip.truncate(200_000)
    raise Refused, "empty_body" if body.blank?

    { to_people: people(:to), cc_people: people(:cc), subject: params[:subject].to_s.squish.truncate(500), body_text: body, files: blobs(review) }.tap do |e|
      raise Refused, "too_many_recipients" if e[:to_people].size + e[:cc_people].size > MailDelivery::RECIPIENTS_MAX
    end
  end

  def people(key)
    rows = params[key].is_a?(Array) ? params[key] : []
    rows.filter_map do |row|
      email = (row.respond_to?(:key?) ? row[:email] : row).to_s.strip.downcase
      next if email.blank?
      raise Refused, "invalid_address" unless email.match?(URI::MailTo::EMAIL_REGEXP) && email.length <= 254

      { "name" => row.respond_to?(:key?) ? Mailboxes::OutgoingEmail.clean_name(row[:name])&.truncate(200) : nil, "email" => email }
    end.uniq { |p| p["email"] }
  end

  def blobs(review)
    known = review ? review.files.map(&:blob).index_by(&:id) : {}
    files = Array(params[:files]).map do |id|
      known[ActiveStorage::Blob.find_signed(id.to_s)&.id] || ApiDirectUpload.blob_for!(id, user: Current.user, hub: current_hub)
    end
    raise Refused, "too_large" if files.sum(&:byte_size) > MailDelivery::FILES_MAX

    files
  rescue ApiDirectUpload::Refused => e
    raise Refused, e.code
  end
end
