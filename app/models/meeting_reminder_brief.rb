# T10 Réunions (ISC-826, #997) — CE QUE LE RAPPEL J-5 EMBARQUE.
#
# Le rappel aux organisateurs (#746) disait « Rappel · « Semisto Day — automne » »
# et rien de plus : à cinq jours de la réunion, la seule chose qu'il apprenait à
# quelqu'un, c'est qu'elle approchait. Ce qu'un organisateur a besoin de savoir à
# J-5 tient en deux phrases : **ce qui est resté ouvert la dernière fois**, et
# **où en est l'ordre du jour** — parce que c'est exactement le travail que le
# rappel lui demande de faire.
#
# Objet de LECTURE pure, DÉRIVÉ à l'affichage. Rien n'est copié dans la
# notification : une notification qui embarquerait le texte figé du jour de son
# envoi mentirait dès la première action soldée. Le brief se recalcule à chaque
# rendu de la ligne, et il est donc toujours vrai.
#
# `nil` quand il n'y a rien à dire — pas de type de réunion (l'événement n'est
# pas une réunion récurrente, D1), ou réunion déjà commencée : un brief de
# préparation sur une réunion en cours n'aurait plus d'objet.
class MeetingReminderBrief
  attr_reader :entry, :viewer

  def self.for(entry:, viewer:)
    return nil unless entry.is_a?(ScheduleEntry) && entry.meeting_type_id && entry.meeting_upcoming?

    new(entry: entry, viewer: viewer)
  end

  def initialize(entry:, viewer:)
    @entry = entry
    @viewer = viewer
  end

  # Combien de points et de pauses l'ordre du jour porte déjà. Zéro est LA
  # valeur intéressante : c'est elle qui fait du rappel un appel à agir.
  def agenda_count = @agenda_count ||= AgendaItem.where(schedule_entry_id: entry.id).count
  def agenda? = agenda_count.positive?

  # Ce qui est resté ouvert à l'édition précédente — lu par `MeetingRecap`, le
  # MÊME calcul que l'encart « La dernière fois » de la page. Deux comptes qui
  # divergeraient vaudraient moins que pas de compte du tout ; et la borne
  # d'accès voyage avec lui (l'édition précédente est celle que CE destinataire
  # peut voir, jamais celle qui existe).
  def recap = @recap ||= MeetingRecap.for(entry: entry, viewer: viewer)

  def outstanding_count = recap ? recap.outstanding_count : 0
  def outstanding? = outstanding_count.positive?

  # LA phrase du rappel, en une clé i18n choisie par l'état. L'ordre du jour
  # VIDE est le cas le plus utile des quatre — c'est lui qui fait du rappel un
  # appel à agir — d'où un message qui le nomme au lieu de se taire.
  def message_key
    if outstanding? then agenda? ? "prete" : "a_preparer_avec_restes"
    else agenda? ? "prete_sans_restes" : "a_preparer"
    end
  end
end
