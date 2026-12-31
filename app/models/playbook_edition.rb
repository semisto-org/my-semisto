# v2 : ce que montrent les écrans d'écriture du Playbook en React, comme les
# vues v1 `playbook_chapters/edit`, `playbook_pages/new`, `playbook_pages/edit`
# et `playbook/corbeille`. Les gestes eux-mêmes sont ceux de la v1
# (`PlaybookChapter.compose!`, `PlaybookPage.compose!`, `#revise!`,
# `#set_authors!`, `PlaybookOrder`, la corbeille de la spine) ; les droits
# restent ceux de `Playbook` et des recordables.
#
# Un texte riche qui porte des pièces jointes (image, vidéo, document) ne se
# reprend pas dans l'éditeur de l'app, qui ne sait pas les garder : il se
# modifie dans l'écran v1, dont l'adresse arrive toujours dans `v1` : c'est
# aussi là qu'on ajoute une image ou un document à un texte qui n'en a pas.
class PlaybookEdition
  include RecordingThread
  include ActionView::Helpers::TranslationHelper

  PATHS = Rails.application.routes.url_helpers

  attr_reader :user, :hub

  def initialize(user, hub)
    @user = user
    @hub = hub
  end

  # Le chapitre à modifier (admins) : titre, présentation, co-auteurs, rang.
  def chapter(recording)
    c = recording.recordable
    ranks = Playbook.chapters(hub).map(&:id)
    coauthors = c.coauthorships.includes(:user).map(&:user)
    {
      id: recording.id,
      title: recording.title,
      link: "/app/playbook/chapters/#{recording.id}",
      description: rich_text(c.description),
      v1: PATHS.edit_playbook_chapter_path(recording),
      coauthors: coauthors.map { person(_1) },
      candidates: (members - coauthors).map { person(_1) },
      rank: { position: ranks.index(recording.id).to_i + 1, total: ranks.size }
    }
  end

  # Le formulaire d'une nouvelle page : l'auteur proposé est la personne.
  def new_page(recording_chapter)
    {
      chapter: { id: recording_chapter.id, title: recording_chapter.title, link: "/app/playbook/chapters/#{recording_chapter.id}" },
      **shared_settings,
      authors: [ user.id ]
    }
  end

  def page(recording)
    page = recording.recordable
    chapter = recording.parent
    {
      id: recording.id,
      title: recording.title,
      link: "/app/playbook/pages/#{recording.id}",
      chapter: { id: chapter.id, title: chapter.title, link: "/app/playbook/chapters/#{chapter.id}" },
      body: rich_text(page.body),
      v1: PATHS.edit_playbook_page_path(recording),
      status: page.status,
      page_key: page.key_page,
      reviewed_on: page.review_on&.iso8601,
      authors: page.page_authors.map(&:user_id),
      **shared_settings
    }
  end

  # La corbeille du Playbook (admins) : chapitres et pages supprimés, sans
  # limite de temps.
  def trash
    discarded = Playbook.recordings(hub, %w[PlaybookPage PlaybookChapter])
                    .where(status: "trashed").includes(:parent).order(trashed_at: :desc, id: :desc)
    {
      intro: t("playbook.corbeille_intro"),
      empty: t("playbook.corbeille_vide"),
      elements: discarded.map do |r|
        {
          id: r.id,
          title: r.title,
          kind: t(r.recordable_type == "PlaybookChapter" ? "playbook.genre_chapitre" : "playbook.genre_page"),
          chapter: r.parent&.title,
          deleted_on: t("playbook.supprime_le", date: I18n.l(r.trashed_at || r.updated_at, format: :short))
        }
      end
    }
  end

  # Les auteurs choisis, bornés aux membres du hub, dans l'ordre reçu ; au
  # moins un (la personne), comme la v1.
  def chosen_authors(ids)
    ids = Array(ids).map { Integer(_1, exception: false) }.compact.uniq
    ids = hub.users.where(id: ids).pluck(:id).sort_by { ids.index(_1) }
    ids.presence || [ user.id ]
  end

  def members = @members ||= hub.users.where(kind: "human").by_name.to_a

  private

  def shared_settings
    {
      statuses: PlaybookPage::STATUSES.map { { key: _1, label: t("playbook.statuts.#{_1}") } },
      members: members.map { person(_1) }
    }
  end

  def rich_text(rich)
    { editable: editable_source_with_attachments?(rich), source_html: editable_source_with_attachments?(rich) ? html_source_with_attachments(rich) : nil }
  end

  def person(u) = { id: u.id, name: u.full_name.presence || u.display_name }
end
