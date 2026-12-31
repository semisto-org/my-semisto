require "set"

# #1176 (ISC-1100 → ISC-1102) — LA PASSE QUI RÉPARE LES FICHES CONTACTS.
#
# Les règles vivent dans `ContactNameNormalizer`, qui ne connaît pas la base.
# Ici on fait les trois choses qu'une passe sur des DONNÉES RÉELLES doit faire, et
# qu'aucune d'elles ne se laisse promettre en commentaire :
#
# 1. **Elle se relit avant d'écrire.** `report` ne touche à RIEN. C'est ce qu'on
#    colle dans la PR et ce que Michael relit avant de confirmer — il a saisi une
#    partie de ces valeurs à la main, il doit pouvoir vérifier le découpage.
#    Écrire demande un geste explicite (`CONFIRM=oui-corriger` côté rake).
#
# 2. **Elle est IDEMPOTENTE.** Le verdict se calcule à partir de l'état courant,
#    pas d'un drapeau : rejouée sur un CRM déjà corrigé, elle ne change rien, et
#    elle ne repasse jamais sur une correction faite à la main dans Contacto.
#
# 3. **Elle ne détruit pas d'information.** Le nom de famille est rangé en casse
#    CIVILE (« Girardin », « van den Berg ») et jamais en capitales : les capitales
#    sont un rendu, `Contact#display_name`. Ce qu'elle ne sait pas trancher, elle
#    ne le touche pas — elle le liste en « ambiguë », et c'est le travail manuel
#    qui reste.
#
# ISOLATION : le lexique est construit HUB PAR HUB (`Current.hub` n'a rien à
# faire ici, la passe est hors requête). Les prénoms du CRM d'un hub ne servent
# jamais à décider du CRM d'un autre.
class ContactNamesUniformisation
  Row = Struct.new(
    :id, :hub, :first_name_before, :name_before, :first_name_after, :name_after,
    :rule, :state, :ambiguous, :error, keyword_init: true
  ) do
    def change? = %w[redressée recasée].include?(state)
    def ambiguous? = !!ambiguous
    def before = [ first_name_before, name_before ].map { |v| v.presence || "∅" }.join(" / ")
    def after = [ first_name_after, name_after ].map { |v| v.presence || "∅" }.join(" / ")
  end

  # Le rapport, SANS rien écrire (ISC-1102).
  def self.report(hubs: Hub.all) = new(hubs: hubs).rows

  # Le rapport, ET l'écriture. N'est appelé que derrière `CONFIRM=oui-corriger`.
  def self.perform!(hubs: Hub.all) = new(hubs: hubs).perform!

  # Le rapport rendu en texte : une ligne par fiche EXAMINÉE qui change ou qui
  # reste ambiguë, puis les totaux. Les fiches déjà justes ne sont pas imprimées —
  # un rapport de 300 lignes « inchangée » ne se relit pas.
  def self.to_text(rows)
    interesting = rows.select { |l| l.change? || l.ambiguous? || l.state == "refusée" }
    body =
      if interesting.empty?
        "(rien à corriger)"
      else
        interesting.map { |l|
          detail = l.error.presence || l.rule.to_s
          "##{l.id.to_s.ljust(6)} #{l.before.ljust(40)} → #{l.after.ljust(40)} [#{l.state} · #{detail}]"
        }.join("\n")
      end

    "#{body}\n\n#{totals(rows)}"
  end

  # Les totaux par catégorie. « ambiguës » recoupe volontairement les autres :
  # une fiche peut être recasée ET rester ambiguë sur l'ordre — les deux faits
  # comptent, et les masquer l'un derrière l'autre ferait mentir le rapport.
  def self.totals(rows)
    by_state = rows.group_by(&:state).transform_values(&:size)
    "#{by_state['redressée'].to_i} redressée(s), #{by_state['recasée'].to_i} recasée(s), " \
      "#{by_state['inchangée'].to_i} inchangée(s), #{by_state['refusée'].to_i} refusée(s) " \
      "— dont #{rows.count(&:ambiguous?)} ambiguë(s) — sur #{rows.size} fiche(s) examinée(s)."
  end

  # La liste des fiches que l'heuristique n'a pas su trancher : c'est le travail
  # manuel qui restera, et il a sa place dans la PR.
  def self.ambiguous_to_text(rows)
    ambiguous = rows.select(&:ambiguous?)
    return "(aucune fiche ambiguë)" if ambiguous.empty?

    ambiguous.map { |l| "##{l.id.to_s.ljust(6)} #{l.before}  (hub #{l.hub})" }.join("\n")
  end

  def initialize(hubs: Hub.all)
    @hubs = hubs
  end

  def rows = @rows ||= @hubs.map { |hub| rows_for(hub) }.flatten

  def perform!
    rows.each do |row|
      next unless row.change?

      contact = Contact.find_by(id: row.id)
      next if contact.nil?

      begin
        contact.update!(first_name: row.first_name_after, last_name: row.name_after)
      rescue ActiveRecord::RecordInvalid => e
        # Une fiche refusée par une validation (doublon d'e-mail historique, par
        # exemple) ne doit PAS arrêter la passe : on la nomme et on continue.
        row.state = "refusée"
        row.error = e.record.errors.full_messages.to_sentence
      end
    end
    rows
  end

  private

  def rows_for(hub)
    records = hub.contacts.people.order(:id).pluck(:id, :first_name, :last_name)
    normalizer = ContactNameNormalizer.new(**lexique(records))

    records.map do |id, first_name, name|
      verdict = normalizer.verdict(first_name: first_name, last_name: name)
      Row.new(
        id: id, hub: hub.slug,
        first_name_before: first_name, name_before: name,
        first_name_after: verdict.first_name, name_after: verdict.name,
        rule: verdict.rule, ambiguous: verdict.ambiguous?,
        state: state_for(verdict, first_name, name)
      )
    end
  end

  def state_for(verdict, first_name, name)
    return "redressée" if verdict.inversion?
    return "inchangée" if verdict.first_name == first_name && verdict.name == name

    "recasée"
  end

  # LE LEXIQUE DU HUB (ISC-1100, règle 2).
  #
  # `ambiguous_words` — les mots qui figurent des DEUX côtés du CRM. « Martin »,
  # « Simon », « Laurent » sont des prénoms ET des noms de famille courants :
  # c'est exactement là que la règle 2 produirait un faux positif, donc elle
  # s'abstient. On le déduit du CRM lui-même plutôt que d'une liste écrite à la
  # main, qui serait fausse dès le premier hub suivant.
  #
  # `known_first_names` — les prénoms déjà présents ET non ambigus. On n'apprend
  # QUE des fiches dont l'ordre est prouvé par la casse : nom de famille en
  # capitales, prénom non. C'est le seul auto-témoignage fiable du CRM, et c'est
  # lui qui fait entrer « Maëlle » ou « Mohammad » dans le lexique, là où une
  # liste embarquée de prénoms ne les aura jamais.
  #
  # Une fiche à l'endroit ORDINAIRE (« Lambert / Pauline », deux casses mixtes)
  # n'apprend rien : dans un CRM d'où l'on sait qu'une fiche sur trois est
  # inversée, elle a une chance sur trois d'enseigner un nom de famille comme
  # prénom — et le désordre se prouverait lui-même. Vu au premier rapport de
  # simulation : « Allard » appris comme prénom bloquait la réparation de
  # « Allard / Christine ».
  def lexique(records)
    first_name_side = Set.new
    name_side    = Set.new
    learned      = Set.new

    records.each do |_id, first_name, name|
      first_name_key = ContactNameNormalizer.key(first_name)
      name_key    = ContactNameNormalizer.key(name)
      first_name_side << first_name_key if first_name_key
      name_side << name_key if name_key
      next if first_name_key.nil?

      proven_order = ContactNameNormalizer.all_in_capitales?(name) &&
                     !ContactNameNormalizer.all_in_capitales?(first_name)
      learned << first_name_key if proven_order
    end

    ambiguous = first_name_side & name_side
    { known_first_names: (learned - ambiguous).to_a, ambiguous_words: ambiguous.to_a }
  end
end
