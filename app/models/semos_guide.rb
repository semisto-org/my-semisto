# LE GUIDE DES SEMOS (epic #826, D32) — dans My Semisto, réservé aux membres (D33).
#
# Dix chapitres dont le texte stable vit en i18n (`semos_guide.fr.yml`) et dont
# toutes les VALEURS viennent de la règle en vigueur (`SemosPolicy`) : quand la
# fonte passe de 3 à 2 %, le guide le dit le jour même, sans qu'on y touche.
# Le chapitre 6 est la charte elle-même ; le chapitre 9, le journal des
# changements, est généré depuis l'historique des règles.
#
# LE GUIDE NE PROMET PAS CE QUE LE SYSTÈME NE FAIT PAS ENCORE. Un paragraphe
# marqué `soon:` dans la locale décrit un mécanisme à venir ; il s'affiche avec
# « Pas encore en service » tant que `LIVE` ne l'allume pas. Livrer l'émission
# nocturne, c'est aussi passer `emission: true` ici.
class SemosGuide
  CHAPTERS = %w[why earn spend demurrage overdraft charter ledger governance journal faq].freeze

  LIVE = {
    emission: true,      # crédit nocturne des heures « Semos » (phase 4, ISC-1603)
    history: true,       # historique reconnu, étalé (phase 8, ISC-1608)
    client_share: true,  # part offerte au client (phase 5, ISC-1604)
    outlets: true,       # débouchés des pôles (phase 7, ISC-1607)
    transfers: true,     # transferts entre membres (ISC-1609)
    demurrage: true,     # fonte mensuelle (phase 6, ISC-1605)
    control: true        # contrôle nocturne (ISC-1610)
  }.freeze

  Chapter = Data.define(:key, :number, :title, :summary, :paragraphs)
  Paragraph = Data.define(:text, :soon)
  Question = Data.define(:question, :answer)
  JournalEntry = Data.define(:date, :lines, :upcoming)

  EXAMPLE_BALANCE_CENTS = 1_000

  attr_reader :policy, :hub

  def initialize(policy, live: LIVE)
    @policy = policy
    @hub = policy.hub
    @live = live
  end

  def self.chapter?(key) = CHAPTERS.include?(key.to_s)

  def chapters = CHAPTERS.each_with_index.map { |key, index| chapter(key, index + 1) }

  def chapter_for(key)
    index = CHAPTERS.index(key.to_s) or return nil
    chapter(key.to_s, index + 1)
  end

  def neighbours(key)
    index = CHAPTERS.index(key.to_s)
    [ index&.positive? ? CHAPTERS[index - 1] : nil, CHAPTERS[index.to_i + 1] ]
  end

  def questions
    I18n.t("semos.guide.chapters.faq.questions").map do |item|
      Question.new(question: interpolate(item[:q]), answer: interpolate(item[:a]))
    end
  end

  def charter = SemosCharter.new(policy)

  # Le journal : chaque règle du hub, de la plus récente à la plus ancienne, et
  # les versions de la charte. Une règle future est annoncée « à venir ».
  def journal
    policies = hub.semos_policies.chronological.to_a
    entries = policies.each_with_index.map do |current, index|
      lines = index.zero? ? [ opening_line(current) ] : change_lines(policies[index - 1], current)
      JournalEntry.new(date: current.effective_from, lines: lines, upcoming: current.effective_from > Date.current)
    end
    SemosCharter::PUBLISHED_ON.each do |version, date|
      entries << JournalEntry.new(date: date, lines: [ I18n.t("semos.guide.journal.charter", version: version) ], upcoming: date > Date.current)
    end
    entries.sort_by { |entry| [ entry.date, entry.lines.first ] }.reverse
  end

  # Recherche plein texte, sans accents ni casse : les chapitres dont le
  # titre, le résumé, un paragraphe (ou la charte, la FAQ) contiennent le mot.
  def search(query)
    needle = normalize(query)
    return [] if needle.blank?
    chapters.select { |chapter| normalize(searchable_text(chapter)).include?(needle) }
  end

  def values
    @values ||= {
      initial_credit: Semos.amount(policy.initial_credit_cents),
      floor: Semos.amount(policy.member_floor_cents),
      starting_margin: Semos.amount(policy.initial_credit_cents - policy.member_floor_cents),
      demurrage: Semos.percent(policy.demurrage_rate_bp),
      demurrage_year: Semos.percent((yearly_demurrage_bp / 100.0).round * 100),
      history_spread: SemosCharter.spread_text(policy.history_spread_months),
      invoice_fee: Semos.percent(policy.invoice_fee_rate_bp),
      supplies_fee: Semos.percent(policy.supplies_fee_rate_bp),
      client_share: Semos.percent(policy.client_share_rate_bp),
      reference_rate: ActiveSupport::NumberHelper.number_to_currency(policy.reference_hourly_rate_cents / 100.0, unit: "€", format: "%n %u", separator: ",", delimiter: " ", strip_insignificant_zeros: true),
      example_balance: Semos.amount(EXAMPLE_BALANCE_CENTS),
      example_month: Semos.amount(after_months(EXAMPLE_BALANCE_CENTS, 1)),
      example_year: Semos.amount(after_months(EXAMPLE_BALANCE_CENTS, 12)),
      opened_on: Semos.date(opened_on),
      cutoff_on: Semos.date(opened_on - 1),
      pot_balance: Semos.amount(pot_balance_cents)
    }
  end

  # L'ouverture des Semos du hub : sa toute première règle. La veille est la
  # date de coupure de l'historique (D35).
  def opened_on = @opened_on ||= hub.semos_policies.minimum(:effective_from) || policy.effective_from

  # Le solde du pot commun du hub (D1), nourri par la part des factures.
  def pot_balance_cents
    hub.semos_accounts.find_by(kind: "community_pot")&.balance_cents.to_i
  end

  # Le nombre de mouvements inscrits au registre du hub (chapitre 7).
  def ledger_size
    accounts = hub.semos_accounts.select(:id)
    SemosEntry.where(debit_account_id: accounts).or(SemosEntry.where(credit_account_id: accounts)).count
  end

  # Le catalogue des débouchés en vente aujourd'hui (chapitre 3, D32) : la table
  # se lit dans ce que les pôles publient, elle n'est écrite nulle part.
  def outlets
    SemosOutlet.where(hub_id: hub.id).on_sale.includes(:pole).ordered.to_a
  end

  # Ce que la prochaine fonte retirerait à ce solde (centi-Semos), arrondi.
  def next_demurrage_cents(balance_cents) = Semos::MonthEnd.amount_for(balance_cents, policy.demurrage_rate_bp)

  private

  def chapter(key, number)
    base = "semos.guide.chapters.#{key}"
    paragraphs = Array(I18n.exists?("#{base}.paragraphs") ? I18n.t("#{base}.paragraphs") : nil).map do |item|
      if item.is_a?(Hash)
        soon = item[:soon]&.to_sym
        Paragraph.new(text: interpolate(item[:text]), soon: (soon unless @live.fetch(soon, false)))
      else
        Paragraph.new(text: interpolate(item), soon: nil)
      end
    end
    Chapter.new(key: key, number: number, title: I18n.t("#{base}.title"),
                summary: interpolate(I18n.t("#{base}.summary")), paragraphs: paragraphs)
  end

  def interpolate(text) = text.to_s % values

  def yearly_demurrage_bp = 10_000 - after_months(10_000, 12)

  def after_months(cents, months)
    (cents * ((10_000 - policy.demurrage_rate_bp) / 10_000.0)**months).round
  end

  def opening_line(policy)
    guide = policy == self.policy ? self : SemosGuide.new(policy)
    I18n.t("semos.guide.journal.opening", **guide.values.slice(:initial_credit, :demurrage, :floor, :history_spread))
  end

  def change_lines(before, after)
    SemosPolicy::RATIFIED_2026_09_20.keys.filter_map do |attribute|
      from, to = before.public_send(attribute), after.public_send(attribute)
      next if from == to
      I18n.t("semos.guide.journal.change", label: I18n.t("semos.guide.journal.labels.#{attribute}"),
             from: format_value(attribute, from), to: format_value(attribute, to))
    end
  end

  def format_value(attribute, value)
    case attribute.to_s
    when /_bp\z/ then Semos.percent(value)
    when "reference_hourly_rate_cents" then "#{Semos.amount(value)} €"
    when /_cents\z/ then "#{Semos.amount(value)} Semos"
    when "history_spread_months" then I18n.t("semos.charter.history_spread.months", count: value)
    else value.to_s
    end
  end

  def searchable_text(chapter)
    parts = [ chapter.title, chapter.summary, *chapter.paragraphs.map(&:text) ]
    parts += charter.articles.flat_map { |a| [ a.title, a.body ] } if chapter.key == "charter"
    parts += questions.flat_map { |q| [ q.question, q.answer ] } if chapter.key == "faq"
    parts += journal.flat_map(&:lines) if chapter.key == "journal"
    parts.join(" ")
  end

  def normalize(text) = I18n.transliterate(text.to_s).downcase.squish
end
