# v2: what the « Nouveau message » screen needs (`MessagesController#new` in
# v1), for the React app: the board, its categories, who « abonnés » will warn
# and who can be picked one by one.
#
# No access rule is rewritten here:
#   · the project arrives already resolved in `Project.openable_by` of ITS hub
#     (the controller, like the Messages tab);
#   · the board is one of the project's visible boards
#     (`MessagesDuProjet#tableaux`), the first one when none is named;
#   · composing is offered only where `Project#writable_by?` says so; the
#     publication itself goes through `POST /message_boards/{id}/messages`
#     (or `/drafts`), where `ProjectWriteGuarded` refuses at the model.
#
# The categories are those v1 proposes (`NouvellesDuMois.proposees`): « Nouvelles
# du mois » only for whoever may post it. The « abonnés » list is the one
# `NotifyChooser#notify_post` warns (the project's human members, minus me),
# so the screen never says one thing and does another.
class MessageComposer
  class NotWritable < StandardError; end

  attr_reader :user, :project, :hub, :board

  def initialize(user, project, hub, board_id: nil)
    @user = user
    @project = project
    @hub = hub
    boards = MessagesDuProjet.new(user, project, hub).tableaux
    @board = board_id.present? ? boards.find { |b| b.id == board_id.to_i } : boards.first
    raise ActiveRecord::RecordNotFound unless @board
    raise NotWritable unless project.writable_by?(user)
  end

  def as_json(*)
    {
      project: { id: project.id, name: project.name, hub_id: project.hub_id },
      board: { id: board.id, title: board.title },
      categories: categories.map { |c| { id: c.id, label: c.label, news: MySemisto::NouvellesDuMois.categorie?(c) } },
      subscribers: (project.notified_members.to_a - [ user ]).map { person(_1) },
      people: project.assignable_users.to_a.reject { _1.id == user.id || _1.ai? }.map { person(_1) }
    }
  end

  # The categories offered for a message of this project; `keep` stays offered
  # when editing a message that already carries it.
  def self.categories_for(project, user, keep: nil)
    begin
      MessageCategory.seed_defaults!(project)
    rescue ActiveRecord::RecordNotUnique
      nil # two first openings at once: the set the first one wrote is enough
    end
    MySemisto::NouvellesDuMois.proposees(MessageCategory.where(bucket: project).ordered.to_a, user, garder: keep)
  end

  private

  def categories = self.class.categories_for(project, user)

  def person(u) = { id: u.id, name: u.display_name }
end
