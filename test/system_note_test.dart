import 'package:flutter_test/flutter_test.dart';
import 'package:august/data/models.dart';

/// Your person's system notes, in this phone's words.
void main() {
  test('by their name, and what is theirs as theirs', () {
    expect(
      theirNote('You changed the theme to Dusk', 'Rohan'),
      'Rohan changed the theme to Dusk',
    );
    expect(
      theirNote('You changed your name to Ro', 'Rohan'),
      'Rohan changed their name to Ro',
    );
    expect(
      theirNote('You changed your profile picture', 'Rohan'),
      'Rohan changed their profile picture',
    );
    expect(
      theirNote('You removed your profile picture', 'Rohan'),
      'Rohan removed their profile picture',
    );
    // "your days together" are both of yours.
    expect(
      theirNote(
        'You set your days together to count from the day you paired',
        'Rohan',
      ),
      'Rohan set your days together to count from the day you paired',
    );
    expect(theirNote('New doodle: Plans', 'Rohan'), 'New doodle: Plans');
  });
}
