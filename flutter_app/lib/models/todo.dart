/// A to-do on the user's day plan, with a date and time. A notification
/// fires at that time until it's ticked off.
///
/// Private to the person who made it: stored in `families/{id}/todos/{id}`
/// with an `owner` uid; the app only loads (and notifies) the signed-in
/// user's own, and the Firestore rules only let the owner read or write it.
class Todo {
  final String id;
  final String owner; // uid of the person this to-do belongs to
  final String title;
  final String note;
  final String date; // yyyy-MM-dd
  final int hour;
  final int minute;
  final bool done;

  Todo({
    required this.id,
    required this.owner,
    required this.title,
    required this.note,
    required this.date,
    required this.hour,
    required this.minute,
    required this.done,
  });

  DateTime get dateTime {
    final d = DateTime.tryParse(date) ?? DateTime.now();
    return DateTime(d.year, d.month, d.day, hour, minute);
  }

  bool get isOverdue => !done && dateTime.isBefore(DateTime.now());
  bool get isPending => !done && !dateTime.isBefore(DateTime.now());

  Todo copyWith({bool? done}) => Todo(
        id: id,
        owner: owner,
        title: title,
        note: note,
        date: date,
        hour: hour,
        minute: minute,
        done: done ?? this.done,
      );

  factory Todo.fromMap(String id, Map<String, dynamic> m) => Todo(
        id: id,
        owner: (m['owner'] ?? '') as String,
        title: (m['title'] ?? '') as String,
        note: (m['note'] ?? '') as String,
        date: (m['date'] ?? '') as String,
        hour: ((m['hour'] ?? 9) as num).toInt(),
        minute: ((m['minute'] ?? 0) as num).toInt(),
        done: (m['done'] ?? false) as bool,
      );

  Map<String, dynamic> toMap() => {
        'owner': owner,
        'title': title,
        'note': note,
        'date': date,
        'hour': hour,
        'minute': minute,
        'done': done,
      };
}
