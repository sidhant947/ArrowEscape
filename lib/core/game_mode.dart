enum GameMode {
  classic,
  timeAttack;

  String get label {
    switch (this) {
      case GameMode.classic:
        return 'Classic';
      case GameMode.timeAttack:
        return 'Time Attack';
    }
  }

  String get description {
    switch (this) {
      case GameMode.classic:
        return '3 Lives. Procedural puzzles. Can you beat the timer?';
      case GameMode.timeAttack:
        return 'Race against the clock! Escape arrows to gain extra time.';
    }
  }
}
