# ISC-269 — album photo PAR SESSION. Le lien d'album (Google Photos, …) vit sur la
# session Academy réelle (`ScheduleEntry`, le modèle du calendrier). Colonne STRING
# nullable : nil/"" = pas d'album. La validation de format vit sur le modèle.
class AddPhotoAlbumUrlToScheduleEntries < ActiveRecord::Migration[8.1]
  def change
    add_column :schedule_entries, :photo_album_url, :string
  end
end
