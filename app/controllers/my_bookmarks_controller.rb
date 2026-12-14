class MyBookmarksController < ApplicationController
  before_action :require_hub

  def index
    return if redirige_ecran_du_hub_vers_react

    @recordings = bookmarked
  end

  # Le panneau ancré à la barre du bas.
  def tray
    @recordings = bookmarked.first(6)
    render layout: false
  end

  private

  def bookmarked
    ids = Bookmark.where(user: Current.user, bookmarkable_type: "Recording").order(created_at: :desc).pluck(:bookmarkable_id)
    visible_recordings.where(id: ids).preload(:bucket).index_by(&:id).values_at(*ids).compact
  end
end
