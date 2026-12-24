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

  # {to_people, cc_people, bcc_people, subject, body_text, files} as asked. `kept`: the
  # review or the draft it is written in, whose files are there already.
  def email(kept = nil, blank: false)
    body = params[:body].to_s.strip.truncate(200_000)
    raise Refused, "empty_body" if body.blank? && !blank

    { to_people: people(:to), cc_people: people(:cc), bcc_people: people(:bcc), subject: params[:subject].to_s.squish.truncate(500), body_text: body, files: blobs(kept) }.tap do |e|
      raise Refused, "too_many_recipients" if e.values_at(:to_people, :cc_people, :bcc_people).sum(&:size) > MailDelivery::RECIPIENTS_MAX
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

  # The draft an email comes out of, as its writer last saw it.
  def written_draft
    return nil if params[:draft_id].blank?

    draft = space.drafts.kept.find(params[:draft_id])
    raise Refused, "finish_in_gmail" if draft.gmail_only

    draft
  end

  # Under its lock, for the one who takes it.
  def take!(draft)
    draft.lock!
    raise Refused.new("gone", :conflict) unless MailDraft.standing.exists?(draft.id)
    raise Refused.new("draft_changed", :conflict) unless draft.version == params[:draft_version].to_i
  end

  def blobs(kept)
    known = kept ? kept.files.map(&:blob).index_by(&:id) : {}
    files = Array(params[:files]).map do |id|
      known[ActiveStorage::Blob.find_signed(id.to_s)&.id] || ApiDirectUpload.blob_for!(id, user: Current.user, hub: current_hub)
    end
    raise Refused, "too_large" if files.sum(&:byte_size) > MailDelivery::FILES_MAX

    files
  rescue ApiDirectUpload::Refused => e
    raise Refused, e.code
  end
end
