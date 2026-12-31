# Semos (epic #826) — l'affichage des montants, partout pareil : « 5 », « 0,5 »,
# « −5 » (vrai signe moins), « 3 % ». Les montants sont en centi-Semos.
module Semos
  MINUS = "−".freeze

  def self.amount(cents, signed: false)
    number = ActiveSupport::NumberHelper.number_to_rounded(
      cents.abs / 100.0, precision: 2, strip_insignificant_zeros: true, separator: ",", delimiter: " "
    )
    if cents.negative? then "#{MINUS}#{number}"
    elsif signed && cents.positive? then "+#{number}"
    else number
    end
  end

  # Read an amount typed on a screen (« 1,5 », « 1 000 », « 12,50 ») into
  # cents: the price of an outlet in Semos, its promo amount in euros. It is
  # the project's one reader of typed amounts, `EnteredAmount`: two decimals at
  # most, never rounded (« 1,555 » and « 1.234 » are refused, not read as 1,56
  # or 1,23), no exponent, no `Infinity`. nil when the text does not read; the
  # caller refuses it.
  def self.cents_from_text(text) = EnteredAmount.cents(text)

  def self.percent(basis_points)
    number = ActiveSupport::NumberHelper.number_to_rounded(
      basis_points / 100.0, precision: 2, strip_insignificant_zeros: true, separator: ","
    )
    "#{number} %"
  end

  # « 1er novembre 2026 », « 14 octobre » : la date telle qu'on l'écrit en
  # français, premier du mois compris.
  def self.date(date, year: true)
    day = date.day == 1 ? "1er" : date.day.to_s
    "#{day} #{I18n.l(date, format: year ? '%B %Y' : '%B')}"
  end
end
