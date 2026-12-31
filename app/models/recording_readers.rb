# Qui a consulté la page d'un message (Michael, 2026-10-09 : « je veux qu'on
# affiche qui a consulté la page d'un message »).
#
# CET OBJET NE MESURE RIEN DE NEUF. La trace existe depuis juin : `Read`, une
# ligne par paire personne/recording, posée par `Recording#mark_read!` à chaque
# ouverture de l'écran. `mark_read!` fait `find_or_initialize_by` puis met
# `read_at` à jour, si bien que la ligne porte DEUX dates sans qu'on ait rien à
# ajouter : `created_at` = la PREMIÈRE consultation, `read_at` = la dernière.
# C'est la première qu'on montre — « il l'a vu le 3 », pas « il est repassé
# hier ». L'affichage est donc rétroactif : tout ce qui a été ouvert depuis
# juin est déjà là.
#
# Pas `RecordingVisit` (#822) : elle est purgée chaque nuit au-delà de soixante
# visites par personne. Un lecteur y disparaîtrait de la liste sans avoir rien
# fait.
#
# DEUX LISTES, et l'auteur n'est dans aucune : il n'a pas à « voir » ce qu'il a
# écrit, et le compter gonflerait « Vu par » d'une personne qui n'apprend rien.
#   • `seen` — toute personne qui a ouvert la page, membre du projet ou non (un
#     projet `all_access` se lit par tout le hub) ;
#   • `not_seen` — les MEMBRES du projet qui ne l'ont pas encore ouverte (le hub
#     entier pour le QG, voir `audience`). Pas le hub entier ailleurs : sur un
#     projet ouvert, quarante noms « pas encore vu » ne diraient rien d'utile. Seulement des humains — Nova est membre de chaque
#     projet (voir `Project#people_candidates`) et ne lit pas.
class RecordingReaders
  ReaderView = Struct.new(:user, :first_seen_at, :last_seen_at, keyword_init: true)

  def initialize(recording)
    @recording = recording
  end

  def seen
    @seen ||= @recording.reads.includes(user: { avatar_attachment: :blob })
                       .where.not(user_id: @recording.creator_id)
                       .order(:created_at, :id)
                       .filter_map do |read|
      next unless read.user&.human?

      ReaderView.new(user: read.user, first_seen_at: read.created_at, last_seen_at: read.read_at)
    end
  end

  # Qui est censé lire. Le QG fait exception (Michael, 2026-10-09 : « certains
  # messages seront envoyés sur le canal HQ où il pourrait à terme y avoir 30 à
  # 50 personnes ») : un message du QG s'adresse au hub entier, adhésion au
  # projet ou non. Ailleurs, les membres du projet.
  def audience
    project = @recording.bucket
    project.hq? ? project.hub.users : project.members
  end

  def not_seen
    @not_seen ||= begin
      already = seen.map { |reader| reader.user.id } << @recording.creator_id
      audience.where(kind: "human").where.not(id: already)
              .includes(avatar_attachment: :blob).par_nom.to_a
    end
  end
end
