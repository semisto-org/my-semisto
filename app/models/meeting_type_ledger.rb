# T10 Réunions (ISC-834, #997) — LA PAGE DU TYPE, calculée en un seul endroit.
#
# Une réunion récurrente a une mémoire plus longue que « la dernière fois » :
# au bout de deux ans de Semisto Days, ce qu'on cherche n'est plus l'édition
# précédente mais **ce qui a été décidé, et quand**. Ce registre agrège donc
# deux choses, et deux seulement :
#   • les ÉDITIONS, avec le taux de complétion de leurs actions — de quoi voir
#     d'un coup d'œil quelles éditions ont été soldées et lesquelles traînent ;
#   • le REGISTRE DES DÉCISIONS — les sections « Décisions » des comptes rendus,
#     bout à bout, la plus récente en tête.
#
# **On EXTRAIT, on ne résume pas** — une décision reformulée par la machine n'est
# plus la décision prise. Une édition dont le compte rendu ne porte aucune
# section « Décisions » n'en apporte aucune, plutôt que d'en inventer.
#
# La règle vaut ICI et pas partout : depuis #1173, `MeetingRecap#summary` rend
# bien un RÉSUMÉ narratif — mais un résumé écrit par Nova AU MOMENT du compte
# rendu, et présenté comme un rappel, pas comme la trace d'une décision. Le
# registre, lui, est une trace : il cite.
#
# Objet de LECTURE pure, construit à la demande : rien à persister, rien à
# désynchroniser. Le `viewer` voyage jusqu'ici parce que les éditions sont
# bornées à ce que CE lecteur peut voir (les éditions vivent dans des projets
# différents du hub).
class MeetingTypeLedger
  # Une édition et son bilan. `decisions` = les lignes extraites de la section
  # « Décisions » de SON compte rendu (vide quand il n'y en a pas).
  Edition = Data.define(:entry, :recording, :total, :settled, :decisions) do
    def outstanding = total - settled
    def percent = total.zero? ? 0 : ((settled * 100.0) / total).round
    def complete? = total.positive? && outstanding.zero?
    def actions? = total.positive?
    def decisions? = decisions.any?
  end

  # Les titres qui ouvrent la section des décisions dans un compte rendu. Le
  # gabarit par défaut écrit « ## Décisions » (`MeetingMinutes::GABARIT_DEFAUT`),
  # un gabarit de hub peut écrire « Décisions prises » ou « Nos décisions » — on
  # reconnaît le mot, pas la formule exacte, sinon le registre serait vide chez
  # le premier hub qui a écrit son propre gabarit.
  TITRE_DECISIONS = /d[ée]cision/i

  # Ce qui N'EST PAS une décision, même écrit sous le titre « Décisions » : la
  # phrase que le gabarit demande explicitement quand rien n'a été décidé. La
  # laisser passerait remplirait le registre de non-décisions, et le registre ne
  # vaut que par ce qu'il refuse d'y mettre.
  NON_DECISION = /\Aaucune d[ée]cision/i

  attr_reader :type, :viewer

  def self.for(type:, viewer:) = new(type: type, viewer: viewer)

  def initialize(type:, viewer:)
    @type = type
    @viewer = viewer
  end

  # Les éditions visibles, de la plus récente à la plus ancienne, chacune avec
  # son bilan d'actions et ses décisions. Deux requêtes en tout — les actions de
  # toutes les éditions sont chargées d'un coup puis groupées en mémoire : une
  # page de type porte volontiers vingt éditions, et vingt requêtes de comptage
  # feraient de cette page la plus lente de l'application.
  def editions
    @editions ||= begin
      entries = type.editions_visible_to(viewer).includes(:recording).to_a
      par_entree = MeetingAction.where(schedule_entry_id: entries.map(&:id))
                                .includes(todo_recording: :recordable).group_by(&:schedule_entry_id)
      ActiveRecord::Associations::Preloader.new(records: entries, associations: :meeting_decisions).call
      entries.map do |entry|
        actions = par_entree[entry.id] || []
        Edition.new(entry: entry, recording: entry.recording,
                    total: actions.size, settled: actions.count(&:settled?),
                    decisions: decisions_de(entry))
      end
    end
  end

  def editions? = editions.any?

  # LE REGISTRE : les éditions qui ont décidé quelque chose, dans l'ordre des
  # éditions (la plus récente d'abord). On garde l'édition avec ses lignes —
  # une décision sans sa date ni son édition n'est plus opposable à personne.
  def decisions_register = editions.select(&:decisions?)

  def decisions? = decisions_register.any?
  def decisions_count = decisions_register.sum { |e| e.decisions.size }

  # Le bilan CUMULÉ, celui de l'en-tête : « 34 actions relevées, 27 soldées ».
  def total_actions = editions.sum(&:total)
  def settled_actions = editions.sum(&:settled)

  private

  # L'extraction, sur le HTML d'ActionText : on descend les enfants du fragment
  # jusqu'à un titre qui parle de décisions, puis on récolte les puces (à défaut
  # les paragraphes) jusqu'au titre suivant. Sur le markdown de Nova converti
  # par `NovaHtml`, les titres sont des `h2`/`h3` et les décisions des `li` —
  # mais un compte rendu écrit à la main a le droit d'être plus rustique, d'où
  # le repli sur les paragraphes.
  # Les décisions CONSIGNÉES en séance d'abord (Michael, 2026-12-17), puis
  # celles du compte rendu qui ne les répètent pas.
  def decisions_de(entry)
    consignees = entry.meeting_decisions.map(&:to_line)
    vues = consignees.map { |l| l.downcase.squish }
    consignees + decisions_du_compte_rendu(entry).reject { |l| vues.include?(l.downcase.squish) }
  end

  def decisions_du_compte_rendu(entry)
    return [] unless entry.minutes?

    fragment = Nokogiri::HTML.fragment(entry.minutes.body.to_html)
    dedans = false
    lignes = []
    fragment.children.each do |node|
      next unless node.element?

      if node.name.match?(/\Ah[1-6]\z/)
        # Un nouveau titre ferme la section précédente : on s'arrête dès qu'on a
        # récolté, sinon « Par sujet » viendrait grossir le registre.
        break if dedans
        dedans = node.text.match?(TITRE_DECISIONS)
        next
      end
      next unless dedans

      lignes.concat(node.name.in?(%w[ul ol]) ? textes(node.css("li")) : textes([ node ]))
    end
    lignes.reject { |l| l.match?(NON_DECISION) }
  end

  def textes(noeuds) = noeuds.map { |n| n.text.squish }.reject(&:blank?)
end
