# Best-effort "back to where this recording is shown" routing, shared by every
# controller that acts on an arbitrary recording (public links, drafts, bulk actions,
# the spine). Keeps the recordable-type → path mapping in one place as new tools land.
module RecordingRouting
  extend ActiveSupport::Concern

  # #782 — la table « commentaire → page de son PORTEUR », écrite UNE fois.
  # Trois consommateurs la lisent : `CommentsController` (où revenir après un
  # ajout ou une édition), `ApplicationHelper#comment_permalink` (le lien absolu
  # d'un e-mail de notification), et `RecordingsController#trash` (où revenir
  # quand le geste part sans Turbo). Elle est clé par TYPE de recordable — la
  # forme sous laquelle on tient un commentaire en main ; `CommentsController`
  # en dérive ses clés de paramètres (`message_id`, `todo_id`…) plutôt que d'en
  # tenir une seconde, qui divergerait au premier type commentable ajouté.
  COMMENT_PARENT_PATHS = {
    "Message" => :message_path,
    "Card" => :card_path,
    "CardColumn" => :card_column_path,
    "HillChartSnapshot" => :hill_chart_snapshot_path,
    "InboxForward" => :inbox_forward_path,
    "Todo" => :todo_path,
    "Todolist" => :todolist_path, # T-k — une liste se commente (page de liste)
    "Document" => :document_path,
    "Upload" => :upload_path,
    "CloudLink" => :cloud_link_path,
    "ScheduleEntry" => :schedule_entry_path, # ISC-449 — l'événement hérite du fil
    "Annotation" => :annotation_path, # T7a (ISC-501) — le fil ancré au plan
    "BuilderRequest" => :builder_request_path, # ISC-1136 — la fiche d'une demande
    "PlaybookPage" => :playbook_page_path, # 2026-10-24 — une page du Playbook
    "Retrospective" => :retrospective_path # 2026-10-27 — une rétrospective de projet
  }.freeze

  def recording_redirect_path(recording)
    case recording.recordable_type
    when "Document"  then document_path(recording)
    when "Message"   then message_path(recording)
    when "Upload"    then upload_path(recording)
    when "CloudLink" then cloud_link_path(recording)
    when "Vault"     then vault_path(recording)
    else root_path
    end
  end

  # La page du porteur d'un commentaire, à l'ancre du commentaire. `nil` si le
  # porteur n'a pas de page à lui — à l'appelant de dire où retomber, parce que
  # le bon repli n'est pas le même après un ajout et après une mise à la corbeille.
  def comment_parent_path(comment, anchor: true)
    comment_parent_route(comment) do |route, parent|
      public_send(route, parent, **(anchor ? { anchor: "comment_#{comment.id}" } : {}))
    end
  end

  # La même, en URL absolue — ce que réclame un e-mail de notification.
  def comment_parent_url(comment)
    comment_parent_route(comment) do |route, parent|
      public_send(route.to_s.sub(/_path\z/, "_url"), parent, anchor: "comment_#{comment.id}")
    end
  end

  private

  def comment_parent_route(comment)
    parent = comment.parent
    route = COMMENT_PARENT_PATHS[parent&.recordable_type]
    return nil unless route

    yield(route, parent)
  end
end
