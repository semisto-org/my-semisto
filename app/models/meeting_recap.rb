# T6 Réunions (ISC-810/817, #997) — « LA DERNIÈRE FOIS ».
#
# La mémoire d'une réunion récurrente, calculée en un seul endroit : l'essentiel
# du compte rendu précédent, le bilan des actions PAR PERSONNE, et les seules
# actions restées ouvertes. Trois lecteurs (l'écran, la modale de détail,
# l'API) — un seul calcul : deux comptes qui divergeraient valent moins que pas
# de compte du tout.
#
# **Jamais la liste brute.** C'est la demande explicite de Michael (D5) et le
# cœur du dessin : un Semisto Day relève vingt à trente actions, et personne ne
# relit trente lignes trois mois plus tard. On lit « Maëlle : 6 faites sur 8 »,
# et on plonge dans le détail SI on veut, en modale (D14).
#
# Objet de LECTURE pure, construit à la demande : rien à persister, rien à
# désynchroniser. Le viewer voyage jusqu'ici parce que l'édition précédente est
# bornée à ce que CE lecteur peut voir (les éditions vivent dans des projets
# différents du hub — cf. `ScheduleEntry#previous_meeting`).
class MeetingRecap
  # Le bilan d'UNE personne. `owner` nil = les actions sans porteur, qui
  # comptent quand même : une action que personne ne porte est justement celle
  # qui traîne.
  Tally = Data.define(:owner, :total, :settled, :outstanding) do
    def percent = total.zero? ? 0 : ((settled * 100.0) / total).round
    def complete? = outstanding.zero?
  end

  # ── LE RÉSUMÉ (ISC-1090/1091, #1173) ───────────────────────────────────────
  # Michael, 2026-09-09 : « nous, on avait juste trois bullet points. Moi je
  # préférerais un résumé un peu plus long, en un ou deux paragraphes, qui nous
  # expliquent ce qui s'est passé à la réunion précédente. »
  #
  # 900 caractères : deux paragraphes denses, la longueur qu'on relit debout
  # trois mois plus tard. Au-delà, ce n'est plus un rappel — c'est le compte
  # rendu, et il y a un lien pour ça.
  SUMMARY_LENGTH = 900
  # Deux paragraphes AU PLUS pour le repli : c'est la demande, littéralement.
  SUMMARY_PARAGRAPHS = 2

  attr_reader :entry, :previous, :viewer

  # Nil quand il n'y a rien à se rappeler : pas de type de réunion, ou aucune
  # édition précédente visible. L'encart ne se rend alors pas du tout — pas un
  # encart vide qui occuperait la place sans rien dire (D1 : discret quand vide).
  def self.for(entry:, viewer:)
    previous = entry&.previous_meeting(viewer)
    new(entry: entry, previous: previous, viewer: viewer) if previous
  end

  def initialize(entry:, previous:, viewer:)
    @entry = entry
    @previous = previous
    @viewer = viewer
  end

  def previous_recording = previous.recording

  # CE QUI S'EST PASSÉ LA DERNIÈRE FOIS, raconté — un ou deux paragraphes, pas
  # trois puces arbitraires (ISC-1090).
  #
  # DEUX SOURCES, et une seule règle de préséance. Le texte de NOVA d'abord : il
  # est écrit en même temps que le compte rendu, par la même lecture de la même
  # matière, et il RÉSUME au lieu de découper. À défaut — compte rendu écrit à la
  # main, Nova indisponible, réunion antérieure à cette issue — un REPLI
  # DÉTERMINISTE : les deux premiers paragraphes du compte rendu, en texte brut,
  # bornés à 900 caractères sur une frontière de phrase.
  #
  # Le repli n'invente rien : il n'est pas un résumé, c'est un EXTRAIT qui se
  # présente comme tel. Un résumé faux serait pire que pas de rappel — c'est la
  # raison pour laquelle ce module ne résumait pas lui-même.
  #
  # `nil` quand il n'y a pas de compte rendu : l'encart montre alors sa phrase
  # « Pas de compte rendu écrit pour cette édition », jamais un blanc.
  def summary
    return nil unless previous.minutes?

    summary_paragraphs.presence&.join("\n\n")
  end

  # Le résumé DÉCOUPÉ EN PARAGRAPHES, pour que la vue rende des `<p>` — jamais
  # un bloc avec des retours à la ligne invisibles.
  def summary_paragraphs
    @summary_paragraphs ||= begin
      return [] unless previous.minutes?

      text = previous.recap_summary.to_s.strip
      text.present? ? decouper(text) : repli_de_resume
    end
  end

  # Le résumé vient-il de Nova, ou du repli ? L'écran ne s'en sert pas — l'API
  # oui, et le geste « Regénérer le résumé » aussi : proposer de régénérer ce qui
  # vient déjà de Nova n'a pas le même sens que combler une absence.
  def summary_by_nova? = previous.recap_summary.present?

  def minutes? = previous.minutes?

  # Toutes les actions de l'édition précédente, chargées UNE fois : le bilan,
  # les lignes ouvertes et la modale de détail lisent le même tableau.
  def actions
    @actions ||= MeetingAction.ordered.where(schedule_entry_id: previous.id)
                              .includes(:owner, todo_recording: :recordable).to_a
  end

  # LE BILAN PAR PERSONNE. Ordre : ce qui appelle un geste d'abord — le plus
  # d'actions ouvertes, puis le plus d'actions portées, puis l'alphabet ; les
  # actions sans porteur ferment la marche. Un ordre explicable vaut mieux
  # qu'un ordre naturel de base de données, qui changerait sous les yeux.
  def tallies
    @tallies ||= suivies.group_by(&:owner).map { |owner, list|
      Tally.new(owner: owner, total: list.size,
                settled: list.count(&:settled?), outstanding: list.count(&:outstanding?))
    }.sort_by { |t| [ t.owner ? 0 : 1, -t.outstanding, -t.total, t.owner&.display_name.to_s ] }
  end

  def total = suivies.size
  def settled_count = actions.count(&:settled?)
  def outstanding_count = outstanding_actions.size

  # Une action abandonnée n'est ni faite ni à faire : elle sort du bilan.
  def suivies = actions.reject(&:abandoned?)

  # SEULES les actions restées ouvertes — jamais les trente. C'est la liste que
  # l'encart montre en clair, et la seule qu'on propose de reprendre.
  def outstanding_actions = @outstanding_actions ||= actions.select(&:outstanding?)

  # Les actions de l'édition précédente portées par UNE personne (modale de
  # détail, D14). `user` nil = les sans-porteur, jamais offertes en modale.
  def actions_for(user)
    return [] if user.nil?

    actions.select { |a| a.owner_id == user.id }
  end

  # Celles qui sont DÉJÀ reprises dans l'édition d'aujourd'hui — l'écran
  # bascule alors « Reprendre » en « Reprise », en une seule requête pour toute
  # la liste.
  def carried_source_ids = @carried_source_ids ||= MeetingAction.carried_source_ids(entry)

  def carried?(action) = carried_source_ids.include?(action.id)

  # Ce qu'il reste à reprendre — ce que « Tout reprendre » emporterait.
  def carryable = outstanding_actions.reject { |a| carried?(a) }

  # « Tout reprendre » — la reprise (`MeetingAction#carry_forward!`, ses deux
  # gardes) appliquée à tout ce qui reste à reprendre, en une fois. Écrit ici
  # pour que l'écran et l'API fassent le MÊME geste ; rend les reprises nées.
  def carry_all!(by:)
    carryable.map { |a| a.carry_forward!(to: entry, by: by) }
  end

  private

  def textes(nodes) = nodes.map { |n| n.text.squish }.reject(&:blank?)

  # LE REPLI. Les paragraphes du compte rendu d'abord (`<p>`) ; à défaut, les
  # lignes du texte brut — un CR fait de puces seules n'a aucun `<p>`, et il
  # doit quand même dire quelque chose. Les TITRES de section sont écartés :
  # « L'essentiel » tout seul n'est pas un paragraphe, c'est une étiquette.
  def repli_de_resume
    fragment = Nokogiri::HTML.fragment(previous.minutes.body.to_html)
    fragment.css("h1, h2, h3, h4, h5, h6").each(&:remove)
    blocks = textes(fragment.css("p"))
    blocks = textes(fragment.css("li")) if blocks.empty?
    blocks = previous.minutes.body.to_plain_text.split(/\r?\n+/).map(&:squish).reject(&:blank?) if blocks.empty?

    borner(blocks.first(SUMMARY_PARAGRAPHS))
  end

  def decouper(text) = text.split(/\r?\n{2,}|\r?\n/).map(&:squish).reject(&:blank?)

  # 900 caractères AU TOTAL, coupés sur une frontière de PHRASE — jamais au
  # milieu d'un mot. Quand la coupe tombe avant la première fin de phrase, on
  # recule jusqu'au dernier espace et on pose des points de suspension : mieux
  # vaut un paragraphe visiblement tronqué qu'un mot amputé.
  def borner(paragraphs)
    remaining = SUMMARY_LENGTH
    paragraphs.filter_map do |block|
      next if remaining <= 0

      guard = block.length <= remaining ? block : couper(block, remaining)
      remaining -= (guard.length + 2)
      guard.presence
    end
  end

  def couper(text, limit)
    truncated = text[0, limit]
    finish = truncated.rindex(/[.!?…](?=\s|\z)/)
    return truncated[0..finish].strip if finish && finish > limit / 3

    "#{truncated.sub(/\s+\S*\z/, '').strip}…"
  end
end
