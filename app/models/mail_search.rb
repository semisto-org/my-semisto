# What one looks for in the emails: words, who wrote, when, with a file. As in
# Gmail, all of it is said of one and the same email, and the words may be left out.
class MailSearch
  # A search looks for the beginning of each word.
  WORDS_MAX = 8
  SENDERS = 8

  # `from`: an address; `since` and `through`: days, both included.
  def initialize(query: nil, from: nil, since: nil, through: nil, files: false)
    @words = MailMessage.search_words(query).first(WORDS_MAX)
    # Something was typed, yet nothing one can look for.
    @lost = query.present? && @words.empty?
    @from = from.to_s.strip.downcase.presence
    @since = day(since)
    @through = day(through)
    @files = files
  end

  def filtered? = [ @from, @since, @through ].any? || @files
  def lost? = @lost
  def asked? = !@lost && (@words.any? || filtered?)

  def among(messages, sender: true)
    return messages.none if @lost

    # The words come out of `search_words`: letters and digits only.
    messages = messages.where("mail_messages.search_vector @@ to_tsquery('simple', ?)", @words.map { |w| "#{w}:*" }.join(" & ")) if @words.any?
    messages = messages.where(from_email: @from) if @from && sender
    messages = messages.where(sent_at: @since.beginning_of_day..) if @since
    messages = messages.where(sent_at: ...@through.next_day.beginning_of_day) if @through
    messages = messages.where(id: MailAttachment.where(inline: false).select(:mail_message_id)) if @files
    messages
  end

  # Who wrote the emails it finds, whoever is chosen already: the latest first.
  def senders(messages, typed)
    found = among(messages, sender: false).where(outgoing: false).where.not(from_email: nil)
    text = ActiveRecord::Base.sanitize_sql_like(typed.to_s.squish)
    found = found.where("unaccent(coalesce(mail_messages.from_name, '')) ILIKE unaccent(:q) OR mail_messages.from_email ILIKE :q", q: "%#{text}%") if text.present?
    found.group(:from_email).order(Arel.sql("MAX(mail_messages.sent_at) DESC")).limit(SENDERS)
         .pluck(:from_email, Arel.sql("MAX(mail_messages.from_name)")).map { |email, name| { name: name, email: email } }
  end

  private

  def day(text)
    Date.iso8601(text.to_s) if text.present?
  rescue Date::Error
    nil
  end
end
