# frozen_string_literal: true

# v2 : la section « Discussions » du collectif, hors projet. Comme la
# Bibliothèque et les Tâches, elle vit dans le seau `Library` du hub et
# s'ouvre à tous les membres actifs ; tout membre actif y publie.
#
# Un message peut être restreint à un ou plusieurs groupes
# (`MessageGroupGrant`) : seuls leurs membres (et l'auteur) le voient. La liste
# passe par `Recording.visible_to`, qui retire en SQL les messages fermés à la
# personne (`Bibliotheque.without_closed_messages`).
#
# La forme suit l'onglet Messages d'un projet (`ProjectMessages`), le seau en
# guise de projet, sans brouillons (la section n'en a pas) :
#   · `collectif` : les écrans React savent qu'ils sont hors projet ;
#   · `admin` : épingler et gérer les catégories sont réservés aux admins du hub ;
#   · `groupes` : les groupes du hub, pour le filtre et le composeur.
class CollectiveMessages
  MAX_EXCERPT = 160

  attr_reader :user, :library, :hub

  def initialize(user, library, q: nil, archives: false)
    @user = user
    @library = library
    @hub = library.hub
    @q = q.is_a?(String) ? q.strip.presence : nil
    @archives = archives
  end

  def tableau = @table ||= library.ensure_message_board!(user)

  def self.admin?(user, hub) = hub.memberships.find_by(user: user)&.admin? || false

  # Le nom de la section, lu dans les traductions et jamais dans le titre du tableau :
  # celui-ci est figé à sa création, un tableau d'avant s'appelle encore « Messages ».
  def self.titre = I18n.t("messages_du_collectif.titre", default: "Discussions")

  def self.project_json(library, user)
    { id: library.id, name: titre, hub_id: library.hub_id,
      archived: false, writable: library.writable_by?(user), collectif: true }
  end

  def self.categories(library)
    begin
      MessageCategory.seed_defaults!(library)
    rescue ActiveRecord::RecordNotUnique
      nil # deux premières ouvertures à la fois : la graine de la première suffit
    end
    MessageCategory.where(bucket: library).ordered.to_a
  end

  def self.groupes_du_hub(hub, user)
    my_groups = GroupMembership.where(user_id: user.id).pluck(:group_id).to_set
    Group.where(hub_id: hub.id).order(Arel.sql("LOWER(name)")).map { |g| { id: g.id, name: g.name, mien: my_groups.include?(g.id) } }
  end

  def as_json(*)
    {
      projet: self.class.project_json(library, user),
      tableau: { id: tableau.id, title: self.class.titre },
      admin: self.class.admin?(user, hub),
      archives: @archives,
      categories: self.class.categories(library).map { |c| { id: c.id, label: c.label } },
      groupes: self.class.groupes_du_hub(hub, user),
      messages: messages
    }
  end

  private

  def messages
    base = Recording.visible_to(user, hub).where(parent_id: tableau.id, recordable_type: "Message")
                    .where(status: @archives ? "archived" : "active")
    base = base.where(id: Recording.search(@q).select(:id)) if @q
    rows = MessageBoardSort.sort_rows(base, "newest").includes(:creator, recordable: [ :message_category, :rich_text_body ]).to_a
    ids = rows.map(&:id)
    comments = Recording.where(parent_id: ids, recordable_type: "Comment").active.group(:parent_id).count
    read = Read.where(user: user, recording_id: ids).pluck(:recording_id).to_set
    groups = MessageGroupGrant.where(recording_id: ids).includes(:group).group_by(&:recording_id)
    pinned, other = rows.partition { |r| r.recordable.pinned? }
    (pinned.sort_by { |r| r.recordable.pinned_at } + other).map do |r|
      ligne(r, comments[r.id].to_i, read.include?(r.id), Array(groups[r.id]))
    end
  end

  def ligne(recording, comments, read, grants)
    message = recording.recordable
    label = message.category_label.presence
    {
      id: recording.id,
      title: recording.title,
      category: label && { id: message.message_category&.id, label: label },
      auteur: recording.creator && { id: recording.creator.id, name: recording.creator.display_name },
      created_at: recording.created_at.iso8601,
      extrait: message.body.to_plain_text.to_s.squish.truncate(MAX_EXCERPT).presence,
      commentaires: comments,
      epingle: message.pinned?,
      lu: read,
      groupes: grants.map { |g| { id: g.group_id, name: g.group.name } }.sort_by { |g| g[:name].to_s.downcase }
    }
  end
end
