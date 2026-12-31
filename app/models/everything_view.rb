# « La totale » (/everything, #772) : un lanceur à quatre écrans, et le contenu
# de chacun. Écrit une fois ici, lu par l'écran v1 (`EverythingController`) et
# par l'API de l'écran v2 « Tout » (`Api::V1::MyEverythingController`) : même
# table d'écrans, même plafond, même filtre par personne, même isolation.
#
# Pourquoi `InboxForward` va avec les messages et `Answer` avec les
# commentaires : voir `EverythingController`, qui garde aussi la liste des
# types volontairement absents (`NOT_AGGREGATED`).
class EverythingView
  SCREENS = [
    [ "messages", %w[Message InboxForward] ],
    [ "files",    %w[Document Upload CloudLink] ],
    [ "tasks",    %w[Todo Card] ],
    [ "comments", %w[Comment Answer] ]
  ].freeze
  KEYS = SCREENS.map(&:first).freeze

  # Plafond PAR ÉCRAN (ISC-46, E3) : un outil bavard n'affame pas les autres.
  PER_GROUP_LIMIT = 50

  # Les personnes qu'on peut choisir dans le filtre : celles du hub, et
  # seulement elles. Un id d'un autre hub n'est jamais retenu.
  def self.people(hub) = hub.users.par_nom

  # Un identifiant simple, ou rien : `?person_id[]=…` (un tableau) ou
  # `?person_id[x]=…` (un hash) ne sont pas une personne, et ne doivent pas
  # faire tomber l'écran.
  def self.person_id(hub, raw)
    id = raw.is_a?(String) || raw.is_a?(Integer) ? raw.to_s.strip.presence : nil
    id && id.match?(/\A\d+\z/) && people(hub).exists?(id: id) ? id.to_i : nil
  end

  # Le contenu d'un écran, du plus récent au plus ancien. L'isolation est en
  # SQL (`visible_to`) : ni un autre hub ni un projet inaccessible ne produit
  # de ligne.
  def self.items(user, hub, key, person_id: nil)
    scope = Recording.visible_to(user, hub).active
    scope = scope.where(creator_id: person_id) if person_id
    scope.of_tool(SCREENS.to_h.fetch(key))
         .reverse_chronological
         .preload(:bucket, :creator, :recordable, :parent)
         .limit(PER_GROUP_LIMIT)
         .to_a
  end
end
