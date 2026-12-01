# Michael, 2026-11-27 : « il y a encore trop de notifications. "Préparation de
# réunion" à désactiver, configurable uniquement sur certains types
# d'événements. »
#
# L'appel à sujets J-7 (ISC-827, `MeetingTopicsCallJob`) devient un CHOIX du
# type de réunion, éteint par défaut. Les appels déjà reçus et non lus sont
# marqués lus : ils ne disent plus rien d'utile, et c'est leur empilement qui a
# motivé la demande.
class AddTopicsCallEnabledToMeetingTypes < ActiveRecord::Migration[8.1]
  def up
    add_column :meeting_types, :topics_call_enabled, :boolean, default: false, null: false
    execute <<~SQL
      UPDATE notifications SET read_at = NOW(), updated_at = NOW()
      WHERE kind = 'meeting_topics' AND read_at IS NULL
    SQL
  end

  def down
    remove_column :meeting_types, :topics_call_enabled
  end
end
