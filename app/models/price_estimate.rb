# LE CALCUL DU PRIX d'une activité Academy (2026-11-04, Michael et Mohammad).
#
# Quand on prépare une session, on part de ce qu'elle va coûter pour savoir
# combien demander à chaque participant·e. Deux sortes de coûts :
#   • les coûts FIXES de la session (animation, lieu, déplacements…), qui se
#     répartissent sur le nombre de participant·es visé ;
#   • les coûts PAR PARTICIPANT·E (repas, matériel, hébergement…), qui suivent
#     chaque inscription.
#
#   prix HTVA = (fixes ÷ participant·es visé·es + coûts par participant·e) ÷ (1 − marge)
#   prix TVAC = prix HTVA × (1 + TVA), arrondi aux 5 € ; c'est lui qu'on affiche.
#   seuil     = fixes ÷ (prix HTVA réel − coûts par participant·e), arrondi au-dessus.
#   coût total = fixes + coûts par participant·e × participant·es visé·es.
#
# Le seuil se lit AU PRIX CONSEILLÉ, et ce prix dépend du remplissage visé :
# viser plus d'inscrit·es répartit les fixes sur plus de monde, le prix baisse,
# chaque place rapporte moins, et il en faut donc davantage pour couvrir les
# fixes. Que le seuil bouge avec le nombre visé est voulu (question de Michael,
# 2026-11-11) ; l'écran le dit sous la ligne.
#
# LE PRIX PRATIQUÉ (2026-11-11, Michael) : on peut indiquer le prix TVAC qu'on
# demanderait vraiment. Le prix conseillé reste affiché tel quel ; le seuil, le
# bénéfice, la marge réelle et « Appliquer ce prix » suivent alors le prix
# pratiqué. Vide : tout suit le prix conseillé, comme avant.
#
# Les montants sont HTVA : l'Academy facture avec TVA, la TVA de ses achats se
# récupère, et ce que coûte vraiment une dépense est son montant hors TVA.
#
# Même forme à deux endroits : `projects.price_estimate` (la session) et
# `training_types.cost_model` (le modèle du type, qui pré-remplit chaque session
# — choix de Michael, 2026-11-04). Cette classe ne touche pas la base : elle lit
# un hash et calcule. Le JavaScript de l'écran (`price_calculator_controller.js`)
# refait le même calcul en direct ; `test/models/price_estimate_test.rb` garde
# les chiffres.
class PriceEstimate
  KINDS = %w[trainer venue mileage material meals lodging other].freeze
  PER = %w[session participant].freeze
  DEFAULT_MARGIN = 30
  DEFAULT_VAT = 21
  ROUNDING_CENTS = 500

  # Les lignes proposées d'office, à zéro : la liste de ce à quoi penser.
  PRESETS = [
    { kind: "trainer",  per: "session" },
    { kind: "venue",    per: "session" },
    { kind: "mileage",  per: "session" },
    { kind: "meals",    per: "participant" },
    { kind: "material", per: "participant" },
    { kind: "lodging",  per: "participant" }
  ].freeze

  # Une ligne est aussi une DÉPENSE PRÉVUE du budget de la session (2026-12-24,
  # `Academio::SessionBudget`) : `id` la relie aux vraies dépenses, les autres
  # détails (catégorie, fournisseur, date) se saisissent dans l'onglet Budget. Le
  # calculateur ne les montre pas, et les garde (`keep_details_of`).
  DETAILS = %i[category supplier supplier_contact_id due_on added_on].freeze

  Line = Struct.new(:kind, :label, :per, :quantity, :unit_cents, :id, *DETAILS, keyword_init: true) do
    def per_participant? = per == "participant"
    def total_cents = (quantity.to_d * unit_cents.to_i).round.to_i
    def unit_euros = unit_cents.to_i / 100.0

    def details = DETAILS.index_with { |k| public_send(k) }.compact

    def to_h
      h = { "kind" => kind, "label" => label, "per" => per, "quantity" => quantity.to_d.to_s("F").sub(/\.0\z/, ""), "unit_cents" => unit_cents.to_i }
      h["id"] = id if id
      details.each { |k, v| h[k.to_s] = v.is_a?(Date) ? v.iso8601 : v }
      h
    end
  end

  attr_reader :lines, :participants, :margin_percent, :vat_rate, :practiced_price_incl_vat_cents

  # Depuis ce qui est stocké (clés texte) ou ce qu'envoie le formulaire / l'API
  # (`unit_euros` en euros, virgule acceptée).
  def self.from(hash, vat_rate: nil)
    h = (hash.respond_to?(:to_unsafe_h) ? hash.to_unsafe_h : hash.to_h).stringify_keys
    raw = h["lines"]
    raw = raw.values if raw.is_a?(Hash)
    lines = Array(raw).filter_map { |l| parse_line(l) }
    practiced = if h.key?("practiced_price_euros")
      h["practiced_price_euros"].to_s.strip.empty? ? nil : (decimal(h["practiced_price_euros"]) * 100).round.to_i
    else
      h["practiced_price_incl_vat_cents"]
    end
    new(lines: lines, participants: h["participants"], margin_percent: h["margin_percent"],
        vat_rate: vat_rate.presence || h["vat_rate"], practiced_price_incl_vat_cents: practiced)
  end

  # Le calcul vierge : les lignes d'office à zéro, les km au taux du hub.
  def self.blank(hub, vat_rate: nil)
    lines = PRESETS.map do |p|
      Line.new(kind: p[:kind], per: p[:per], label: I18n.t("price_estimate.kinds.#{p[:kind]}"),
               quantity: p[:kind] == "mileage" ? 0 : 1, unit_cents: p[:kind] == "mileage" ? hub.mileage_rate_cents : 0)
    end
    new(lines: lines, participants: nil, margin_percent: DEFAULT_MARGIN, vat_rate: vat_rate)
  end

  # LE CALCUL D'UNE SESSION : le sien s'il existe ; sinon le modèle de son type,
  # les nuits d'hébergement reprises des séances ; sinon le calcul vierge.
  # `source` dit d'où il vient : l'écran l'annonce.
  def self.for_session(project) = session_estimate(project).identify_lines

  def self.session_estimate(project)
    vat = session_vat(project)
    if project.price_estimate.present?
      return from(project.price_estimate, vat_rate: vat).tap { |e| e.source = "session" }
    end

    model = project.training_type&.cost_model
    if model.present?
      estimate = from(model, vat_rate: vat)
      nights = nights_of(project)
      estimate.lines.each { |l| l.quantity = nights if l.kind == "lodging" && nights.positive? }
      estimate.participants ||= project.max_participants.presence
      return estimate.tap { |e| e.source = "type" }
    end

    blank(project.hub, vat_rate: vat).tap do |e|
      e.participants = project.max_participants.presence
      e.source = "blank"
    end
  end

  private_class_method :session_estimate

  def self.new_line_id = SecureRandom.hex(4)

  # The calculation of an idea of the notebook: its own, otherwise its type's
  # model, otherwise the blank one.
  def self.for_idea(idea)
    return from(idea.price_estimate, vat_rate: DEFAULT_VAT).tap { |e| e.source = "idea" } if idea.price_estimate.present?
    return for_type(idea.training_type) if idea.training_type

    blank(idea.hub, vat_rate: DEFAULT_VAT).tap { |e| e.source = "blank" }
  end

  # The name and unit of each kind of line, as the calculator shows them.
  def self.kinds_catalogue
    KINDS.to_h do |k|
      [ k, { label: I18n.t("price_estimate.kinds.#{k}"), unit: I18n.t("price_estimate.units.#{k}", default: I18n.t("price_estimate.units.other")) } ]
    end
  end

  # Le modèle d'un type d'activité, ou le calcul vierge.
  def self.for_type(type)
    return from(type.cost_model, vat_rate: DEFAULT_VAT).tap { |e| e.source = "type" } if type.cost_model.present?

    blank(type.hub, vat_rate: DEFAULT_VAT).tap { |e| e.source = "blank" }
  end

  # Toutes les activités Academy sont à 21 % (2026-11-04) ; une session réglée
  # ailleurs garde son taux, une session à 0 (l'ancien défaut) prend 21.
  def self.session_vat(project)
    rate = project.vat_rate.to_d
    rate.positive? ? rate : DEFAULT_VAT
  end

  # Les nuits d'une session : deux séances à des jours qui se suivent = une nuit.
  def self.nights_of(project)
    dates = Recording.active.without_cancelled_events
                     .where(recordable_type: "ScheduleEntry", bucket_id: project.id)
                     .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
                     .where.not("se.starts_at" => nil)
                     .pluck("se.starts_at").map { |t| t.in_time_zone.to_date }.uniq
    dates.count { |d| dates.include?(d + 1) }
  end

  def self.parse_line(l)
    l = (l.respond_to?(:to_unsafe_h) ? l.to_unsafe_h : l.to_h).stringify_keys
    label = l["label"].to_s.squish
    kind = KINDS.include?(l["kind"]) ? l["kind"] : "other"
    return nil if label.blank? && kind == "other"

    label = I18n.t("price_estimate.kinds.#{kind}") if label.blank?
    unit_cents = if l.key?("unit_euros")
      (decimal(l["unit_euros"]) * 100).round.to_i
    else
      l["unit_cents"].to_i
    end
    Line.new(kind: kind, label: label.first(120), per: PER.include?(l["per"]) ? l["per"] : "session",
             quantity: [ decimal(l["quantity"].presence || 1), 0 ].max, unit_cents: [ unit_cents, 0 ].max,
             id: l["id"].to_s[/\A\h{8}\z/], category: l["category"].presence, supplier: l["supplier"].presence,
             supplier_contact_id: l["supplier_contact_id"].presence&.to_i, due_on: parse_date(l["due_on"]), added_on: parse_date(l["added_on"]))
  end
  private_class_method :parse_line

  def self.parse_date(value) = value.present? ? Date.iso8601(value.to_s) : nil
  private_class_method :parse_date

  def self.decimal(v) = v.to_s.tr(",", ".").gsub(/[^\d.\-]/, "").to_d

  attr_accessor :source

  def initialize(lines:, participants:, margin_percent:, vat_rate:, practiced_price_incl_vat_cents: nil)
    @lines = lines
    practiced = practiced_price_incl_vat_cents.to_i
    @practiced_price_incl_vat_cents = practiced.positive? ? practiced : nil
    self.participants = participants
    m = margin_percent.to_s.strip.empty? ? DEFAULT_MARGIN : self.class.decimal(margin_percent)
    @margin_percent = m.to_d.clamp(0, 95)
    @vat_rate = vat_rate.to_s.strip.empty? ? DEFAULT_VAT.to_d : self.class.decimal(vat_rate)
  end

  # Une ligne sans identifiant (modèle du type, calcul d'avant le budget) en
  # reçoit un tiré de son contenu : le même à chaque lecture, tant que la session
  # n'a pas enregistré le sien.
  def identify_lines
    seen = Hash.new(0)
    lines.each do |l|
      key = [ l.kind, l.per, l.label ]
      l.id ||= Digest::SHA256.hexdigest([ *key, seen[key] += 1 ].join("|")).first(8)
    end
    self
  end

  # Le calculateur remplace toutes les lignes sans connaître les détails du
  # budget : chaque ligne reconnue (par son id, sinon par son poste) les garde.
  def keep_details_of(previous)
    left = previous.lines.dup
    match = lambda do |line, &test|
      found = left.find(&test) or next
      left.delete_at(left.index { |l| l.equal?(found) })
      line.id = found.id
      found.details.each { |k, v| line[k] = v if line[k].nil? }
    end
    with_id, without = lines.partition(&:id)
    with_id.each { |line| match.call(line) { |l| l.id == line.id } }
    without.each { |line| match.call(line) { |l| [ l.kind, l.per, l.label ] == [ line.kind, line.per, line.label ] } || line.id = self.class.new_line_id }
    self
  end

  def participants=(v)
    n = v.to_i
    @participants = n.positive? ? n : nil
  end

  def fixed_cents = lines.reject(&:per_participant?).sum(&:total_cents)
  def variable_cents = lines.select(&:per_participant?).sum(&:total_cents)
  def any_cost? = fixed_cents.positive? || variable_cents.positive?

  # Ce que coûte la session entière au remplissage visé (2026-11-11, Michael).
  def total_cost_cents
    participants && fixed_cents + variable_cents * participants
  end

  # Le coût de revient d'une place, au remplissage visé.
  def cost_per_participant_cents
    return nil unless participants

    (fixed_cents.to_d / participants).round.to_i + variable_cents
  end

  # Le prix HTVA qui donne exactement la marge visée, avant arrondi.
  def exact_price_excl_vat_cents
    cost = cost_per_participant_cents
    return nil unless cost&.positive?

    (cost.to_d / (1 - margin_percent / 100)).round.to_i
  end

  def vat_factor = 1 + vat_rate / 100

  # LE PRIX À DEMANDER : TVAC, arrondi aux 5 € (jamais 0 € quand il y a des coûts).
  def price_incl_vat_cents
    exact = exact_price_excl_vat_cents
    return nil unless exact

    rounded = ((exact * vat_factor) / ROUNDING_CENTS).round.to_i * ROUNDING_CENTS
    rounded.positive? ? rounded : ROUNDING_CENTS
  end

  # Le HTVA du prix arrondi : celui que la session encaissera vraiment.
  def price_excl_vat_cents
    incl = price_incl_vat_cents
    incl && (incl.to_d / vat_factor).round.to_i
  end

  def vat_cents = price_incl_vat_cents && price_incl_vat_cents - price_excl_vat_cents

  def practiced_price? = !practiced_price_incl_vat_cents.nil?

  # LE PRIX RETENU : le prix pratiqué s'il est indiqué, sinon le prix conseillé.
  # Le seuil, le bénéfice et la marge réelle se calculent dessus.
  def selected_price_incl_vat_cents = practiced_price_incl_vat_cents || price_incl_vat_cents

  def selected_price_excl_vat_cents
    return price_excl_vat_cents unless practiced_price?

    (practiced_price_incl_vat_cents.to_d / vat_factor).round.to_i
  end

  # Ce qu'une place rapporte une fois ses propres coûts payés, au prix retenu.
  def contribution_per_participant_cents = selected_price_excl_vat_cents && selected_price_excl_vat_cents - variable_cents

  # Combien d'inscrit·es il faut pour couvrir les coûts. nil : jamais (le prix
  # ne couvre même pas les coûts d'une place).
  def break_even_participants
    unit = contribution_per_participant_cents
    return nil unless unit&.positive?
    return 0 if fixed_cents.zero?

    (fixed_cents.to_d / unit).ceil.to_i
  end

  # Le bénéfice HTVA avec `count` inscrit·es.
  def net_cents(count = participants)
    return nil unless count && selected_price_excl_vat_cents

    count * contribution_per_participant_cents - fixed_cents
  end

  # La marge réelle, une fois le prix arrondi.
  def actual_margin_percent
    revenue = participants && selected_price_excl_vat_cents && participants * selected_price_excl_vat_cents
    return nil unless revenue&.positive?

    (net_cents.to_d * 100 / revenue).round(1)
  end

  # Ce qui se stocke : les entrées, jamais les résultats (ils se recalculent).
  def to_h
    margin = margin_percent.frac.zero? ? margin_percent.to_i : margin_percent.to_f
    h = { "lines" => lines.map(&:to_h), "participants" => participants, "margin_percent" => margin }
    practiced_price? ? h.merge("practiced_price_incl_vat_cents" => practiced_price_incl_vat_cents) : h
  end

  # Ce que sert l'API : les entrées ET les résultats, mêmes chiffres que l'écran.
  def as_json(*)
    to_h.merge(
      "source" => source, "vat_rate" => vat_rate.to_f,
      "fixed_cents" => fixed_cents, "variable_cents" => variable_cents, "total_cost_cents" => total_cost_cents,
      "cost_per_participant_cents" => cost_per_participant_cents,
      "price_excl_vat_cents" => price_excl_vat_cents, "price_incl_vat_cents" => price_incl_vat_cents,
      "selected_price_excl_vat_cents" => selected_price_excl_vat_cents, "selected_price_incl_vat_cents" => selected_price_incl_vat_cents,
      "break_even_participants" => break_even_participants,
      "net_cents" => net_cents, "actual_margin_percent" => actual_margin_percent&.to_f
    )
  end
end
