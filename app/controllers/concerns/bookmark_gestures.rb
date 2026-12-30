# Putting one's own bookmark on what a screen opens, and taking it off (both
# idempotent). The controller finds the record, so its lens and its perimeter hold.
module BookmarkGestures
  extend ActiveSupport::Concern

  private

  def add_bookmark!(record)
    record.bookmarks.find_or_create_by!(user: Current.user)
    render json: { bookmarked: true }, status: :created
  end

  def remove_bookmark!(record)
    record.bookmarks.where(user: Current.user).destroy_all
    render json: { bookmarked: false }
  end
end
