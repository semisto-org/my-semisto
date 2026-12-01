# T10 Réunions (ISC-827, #997) — L'APPEL À SUJETS J-7.
#
# Une seule colonne, et c'est le marqueur d'IDEMPOTENCE de l'appel : le job
# tourne tous les matins, et sans lui il inviterait sept matins de suite. Sur
# l'ÉVÉNEMENT et non sur la jointure des participants (contrairement au rappel
# J-5, #746, qui rappelle un engagement PERSONNEL) : l'appel à sujets part à
# tout le monde d'un coup, c'est un seul geste collectif — un marqueur par
# personne y ferait croire à sept appels distincts.
class AddTopicsCalledAtToScheduleEntries < ActiveRecord::Migration[8.1]
  def change
    add_column :schedule_entries, :topics_called_at, :datetime
  end
end
