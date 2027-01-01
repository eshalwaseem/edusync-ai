import 'package:edusync_ai/core/navigation/role_navigation.dart';
import 'package:edusync_ai/features/auth/models/user_role.dart';
import 'package:edusync_ai/features/profile/models/responsibilities.dart';
import 'package:flutter_test/flutter_test.dart';

const _matrix = <String, Set<Actor>>{
  'MANAGE_STRUCTURE': {Actor.universityAdmin},
  'MANAGE_USERS': {Actor.universityAdmin},
  'APPOINT_RESPONSIBILITIES': {Actor.universityAdmin},
  'MANAGE_COURSES': {Actor.universityAdmin},
  'VIEW_COURSES': {
    Actor.universityAdmin, Actor.eventsSupervisor, Actor.departmentHead,
    Actor.teacher, Actor.student, Actor.societyLead,
  },
  'MANAGE_MATERIALS': {Actor.teacher},
  'VIEW_MATERIALS': {
    Actor.universityAdmin, Actor.eventsSupervisor, Actor.departmentHead,
    Actor.teacher, Actor.student, Actor.societyLead,
  },
  'ASK_AI_ASSISTANT': {Actor.student, Actor.societyLead},
  'MARK_ATTENDANCE': {Actor.teacher},
  'VIEW_OWN_RECORDS': {Actor.student, Actor.societyLead},
  'SUBMIT_EVENTS': {Actor.departmentHead, Actor.societyLead},
  'REVIEW_EVENTS': {Actor.eventsSupervisor},
  'PUBLISH_EVENTS': {Actor.departmentHead, Actor.societyLead},
  'REGISTER_FOR_EVENTS': {...Actor.values},
  'CONFIRM_PAYMENTS': {Actor.departmentHead, Actor.societyLead},
  'CHECK_IN_TICKETS': {Actor.eventStaff},
  'UNIVERSITY_REPORTS': {Actor.universityAdmin},
};

Set<String> ids(UserRole role, [Responsibilities held = Responsibilities.none]) =>
    {for (final item in navigationFor(role, held)) item.id};

void main() {
  test('no menu item offers what the backend would refuse', () {
    for (final item in navItems) {
      final allowed = _matrix[item.capability];
      expect(allowed, isNotNull, reason: '${item.id}: unknown ${item.capability}');
      expect(
        allowed!.containsAll(item.actors),
        isTrue,
        reason: '${item.id} is shown to ${item.actors} but '
            '${item.capability} allows only $allowed',
      );
    }
  });

  test('a student sees the student items only', () {
    expect(ids(UserRole.student), {
      'courses', 'materials', 'assistant', 'records', 'events',
    });
  });

  test('a teacher sees the teacher items only', () {
    expect(ids(UserRole.teacher), {
      'courses', 'materials', 'attendance', 'events',
    });
  });

  test('an administrator sees the administrator items only', () {
    expect(ids(UserRole.universityAdmin), {
      'structure', 'users', 'responsibilities', 'courses-admin', 'reports',
      'sign-in-settings', 'events',
    });
  });

  test('responsibilities add their items', () {
    expect(
      ids(UserRole.teacher, const Responsibilities(departmentHeadOf: ['SE'])),
      contains('department-events'),
    );
    expect(
      ids(UserRole.teacher, const Responsibilities(eventsSupervisor: true)),
      contains('event-review'),
    );
    expect(
      ids(
        UserRole.student,
        const Responsibilities(societies: [SocietyRole('Coding', 'president')]),
      ),
      contains('society-events'),
    );
    expect(
      ids(UserRole.student, const Responsibilities(eventStaffFor: ['Tech Week'])),
      contains('check-in'),
    );
  });

  test('a plain society member gets no organizer items', () {
    expect(
      ids(
        UserRole.student,
        const Responsibilities(societies: [SocietyRole('Coding', 'member')]),
      ),
      isNot(contains('society-events')),
    );
  });

  test('responsibilities never cross roles', () {
    // Stored by mistake on the wrong role: still not shown (derived like the backend).
    const all = Responsibilities(
      departmentHeadOf: ['SE'],
      eventsSupervisor: true,
      societies: [SocietyRole('Coding', 'president')],
    );
    expect(ids(UserRole.student, all), isNot(contains('event-review')));
    expect(ids(UserRole.teacher, all), isNot(contains('society-events')));
    expect(ids(UserRole.universityAdmin, all), isNot(contains('department-events')));
  });

  test('an item of another role cannot be opened by its id', () {
    expect(navItemFor(UserRole.student, Responsibilities.none, 'users'), isNull);
    expect(navItemFor(UserRole.student, Responsibilities.none, 'courses'), isNotNull);
    expect(navItemFor(UserRole.teacher, Responsibilities.none, 'nope'), isNull);
  });

  test('ids are unique and items live under the role home', () {
    final all = [for (final item in navItems) item.id];
    expect(all.toSet().length, all.length);
    final courses = navItemFor(UserRole.student, Responsibilities.none, 'courses')!;
    expect(routeOf(UserRole.student, courses), '/student/courses');
  });

  test('the bottom bar matches the designs for each role', () {
    List<String> labels(UserRole role) =>
        [for (final tab in tabsFor(role, Responsibilities.none)) tab.label];
    expect(labels(UserRole.student), ['Home', 'Courses', 'AI Chat', 'Profile']);
    expect(labels(UserRole.teacher), ['Home', 'Courses', 'Attendance', 'Profile']);
    expect(
      labels(UserRole.universityAdmin),
      ['Overview', 'Users', 'Structure', 'Profile'],
    );
  });

  test('every tab is home, profile or an item the role may open', () {
    for (final role in UserRole.values) {
      for (final tab in tabsFor(role, Responsibilities.none)) {
        if (tab.id == homeTabId || tab.id == profileTabId) continue;
        expect(navItemFor(role, Responsibilities.none, tab.id), isNotNull,
            reason: '${role.name}: ${tab.id}');
      }
    }
  });

  test('tabs and "More" together hold every item, once', () {
    for (final role in UserRole.values) {
      final tabIds = {for (final t in tabsFor(role, Responsibilities.none)) t.id};
      final more = {for (final i in moreItemsFor(role, Responsibilities.none)) i.id};
      expect(more.intersection(tabIds), isEmpty);
      expect({...more, ...tabIds.difference({homeTabId, profileTabId})},
          ids(role));
    }
  });

  test('tabs go to the role home, a feature page or the profile', () {
    final tabs = tabsFor(UserRole.teacher, Responsibilities.none);
    expect(tabLocation(UserRole.teacher, tabs[0]), '/teacher');
    expect(tabLocation(UserRole.teacher, tabs[2]), '/teacher/attendance');
    expect(tabLocation(UserRole.teacher, tabs[3]), '/profile');
  });
}
