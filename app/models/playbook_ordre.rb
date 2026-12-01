# Monter ou descendre un chapitre ou une page d'un cran : on renumérote la
# liste entière (0, 1, 2…) pour qu'un ordre abîmé se répare au premier geste.
module PlaybookOrdre
  def self.deplacer!(recordings, recording, sens)
    liste = recordings.to_a
    i = liste.index { |r| r.id == recording.id } or return
    j = sens.to_s == "haut" ? i - 1 : i + 1
    return if j.negative? || j >= liste.size

    liste[i], liste[j] = liste[j], liste[i]
    ApplicationRecord.transaction do
      liste.each_with_index { |r, pos| r.recordable.update_columns(position: pos) }
    end
  end
end
