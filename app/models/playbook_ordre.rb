# Monter ou descendre un chapitre ou une page d'un cran : on renumérote la
# liste entière (0, 1, 2…) pour qu'un ordre abîmé se répare au premier geste.
module PlaybookOrdre
  def self.deplacer!(recordings, recording, direction)
    list = recordings.to_a
    i = list.index { |r| r.id == recording.id } or return
    j = direction.to_s == "haut" ? i - 1 : i + 1
    return if j.negative? || j >= list.size

    list[i], list[j] = list[j], list[i]
    ApplicationRecord.transaction do
      list.each_with_index { |r, pos| r.recordable.update_columns(position: pos) }
    end
  end
end
