import Base
import ./Core.bend as Core
import ./Template.bend as Template

# A photo's details, as Host.photo_info reads them from its EXIF:
# taken (YYYY-MM-DD HH:MM), make, model, lens, artist, description, latitude, longitude.
def field(fields: List<&2, String>, n: Nat) -> String:
  match fields n:
    case Nil{} _:
      ""
    case Con{value, _} 0n:
      value
    case Con{_, rest} 1n+left:
      field(rest, left)

# Long values are cut, so a photo cannot fill the prompt.
def line(+label: String, +value: String) -> String:
  Core.choose_match(String.is_empty(value), "", "\n" ++ label ++ ": " ++ String.take(value, 200n))

def place_shown(show: Bool, +latitude: String, +longitude: String) -> String:
  match show:
    case True{}:
      Core.choose_match(String.is_empty(latitude) || String.is_empty(longitude), "",
        "\nPlace: latitude " ++ latitude ++ ", longitude " ++ longitude)
    case False{}:
      ""

def camera(+make: String, +model: String) -> String:
  String.trim(make ++ " " ++ model)

def titled(+body: String) -> String:
  Core.choose_match(String.is_empty(body), "", "\n\nPhoto details:" ++ body)

# The lines added to the prompt; show is False with --hide-location.
def details(+fields: List<&2, String>, show: Bool) -> String:
  titled(line("Taken", field(fields, 0n)) ++ line("Camera", camera(field(fields, 1n), field(fields, 2n))) ++
    line("Lens", field(fields, 3n)) ++ line("Artist", field(fields, 4n)) ++ line("Description", field(fields, 5n)) ++
    place_shown(show, field(fields, 6n), field(fields, 7n)))

# The day the photo was taken, YYYY-MM-DD, or "".
def taken_day(+fields: List<&2, String>) -> String:
  +day = String.take(field(fields, 0n), 10n)
  Core.choose_match(Template.is_date(day), day, "")
