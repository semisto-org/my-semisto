# ISC-1035 (#1113) — LA RÈGLE DU REPLI DE LA PAGE DE RÉUNION, ÉCRITE UNE FOIS.
#
# Michael, 2026-09-04 : « La page d'une réunion est assez dense : ordre du jour,
# notes, enregistrement et transcript, compte-rendu, actions, commentaires. On a
# besoin d'améliorer l'interface pour qu'elle soit moins lourde. »
#
# Ce n'est pas « enlever des choses » : une réunion a des SAISONS, et chaque
# saison n'a besoin que d'une partie de la page. Rien ne disparaît — les sections
# sans objet à ce moment-là arrivent REPLIÉES, et leur en-tête dit ce qu'elles
# contiennent (« Ordre du jour · 6 points ») : replier en cachant le fait qu'il y
# a du contenu serait pire que la densité d'avant.
#
# Le squelette existait déjà (`meeting_ended?`, `meeting_running?`) et
# `show.html.erb` s'en servait à UN endroit (`skip_minutes:`) sans que la règle
# soit écrite nulle part. Elle l'est ici, et nulle part ailleurs.
module MeetingSectionsHelper
  # Ce qui est REPLIÉ, saison par saison. Tout ce qui n'est pas nommé arrive
  # déplié.
  #
  #   avant   — on prépare : ordre du jour, participants, « la dernière fois ».
  #             Le transcript, le compte rendu et le tri des actions n'ont pas
  #             encore d'objet (les deux premiers ne se rendent même pas).
  #   pendant — on tient la réunion : ordre du jour, notes, actions, présence.
  #             « La dernière fois » a fini son travail au moment où l'on
  #             démarre.
  #   après   — on relit : compte rendu, actions, transcript. L'ordre du jour et
  #             les notes de séance ont produit ce qu'ils avaient à produire ;
  #             « la dernière fois » parle de l'édition PRÉCÉDENTE, que le compte
  #             rendu de celle-ci remplace.
  FALLBACKS = {
    avant:   %i[transcript minutes actions].freeze,
    pendant: %i[last_time].freeze,
    apres:   %i[agenda notes last_time].freeze
  }.freeze

  # Les trois saisons dérivent des DEUX horodatages, jamais d'un troisième état
  # stocké : `meeting_ended?` et `meeting_running?` s'excluent par construction
  # (`meeting_running?` exige `meeting_ended_at.nil?`).
  def meeting_season(entry)
    return :apres   if entry.meeting_ended?
    return :pendant if entry.meeting_running?

    :avant
  end

  def meeting_section_open?(entry, section)
    return true if actions_to_prepare?(entry, section)

    !FALLBACKS.fetch(meeting_season(entry)).include?(section)
  end

  # UNE exception à la table, et elle est nommée. AVANT la réunion, le relevé
  # d'actions se replie tant qu'il est VIDE : c'est alors du décor. Dès qu'il
  # porte quelque chose, il reste ouvert — parce que la seule façon de le remplir
  # avant une réunion, c'est de REPRENDRE une action restée ouverte la dernière
  # fois, depuis l'encart juste au-dessus. Replier le résultat du geste qu'on
  # vient de faire, c'est le faire disparaître.
  #
  # Ce n'est pas une intuition de dernière minute : `last_time_test` l'a attrapé
  # sur-le-champ — « Écrire le protocole d'accueil des stagiaires » était bien
  # dans le DOM après la reprise, et CALCULÉ invisible.
  def actions_to_prepare?(entry, section)
    section == :actions && meeting_season(entry) == :avant && entry.meeting_actions.any?
  end

  # Le compteur de l'en-tête replié — « Ordre du jour · 6 points ». Nil quand la
  # section est vide : « · 0 point » est un reproche, pas une information.
  #
  # Il se calcule au rendu de la PAGE, pas à la diffusion Turbo : les sections
  # qui bougent en direct (ordre du jour, notes, actions) sont précisément celles
  # que la règle laisse DÉPLIÉES pendant la réunion, où leur contenu vivant est
  # sous les yeux. Un compteur d'en-tête ne peut donc vieillir que sur une
  # section repliée, c'est-à-dire une section que personne n'est en train de
  # modifier.
  def meeting_section_count(entry, section)
    case section
    when :agenda
      n = entry.agenda_items.size
      t("agenda.compteur", count: n) if n.positive?
    when :notes
      n = entry.meeting_notes.size
      t("meeting_notes.compteur", count: n) if n.positive?
    when :actions
      n = entry.meeting_actions.size
      t("meeting_actions.compteur", count: n) if n.positive?
    when :minutes
      t("meeting_minutes.compteur") if entry.minutes?
    when :transcript
      t("meeting_transcript.compteur") if entry.meeting_transcript
    end
  end
end
