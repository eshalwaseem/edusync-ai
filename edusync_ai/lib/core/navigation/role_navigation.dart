import 'package:material_ui/material_ui.dart';

import '../../features/auth/models/user_role.dart';
import '../../features/profile/models/responsibilities.dart';
import '../router/routes.dart';

enum Actor {
  universityAdmin,
  eventsSupervisor,
  departmentHead,
  teacher,
  student,
  societyLead,
  eventStaff,
}

Set<Actor> actorsFor(UserRole role, Responsibilities held) => switch (role) {
      UserRole.universityAdmin => {Actor.universityAdmin},
      UserRole.teacher => {
          Actor.teacher,
          if (held.isDepartmentHead) Actor.departmentHead,
          if (held.eventsSupervisor) Actor.eventsSupervisor,
          if (held.isEventStaff) Actor.eventStaff,
        },
      UserRole.student => {
          Actor.student,
          if (held.leadsASociety) Actor.societyLead,
          if (held.isEventStaff) Actor.eventStaff,
        },
    };

class NavItem {
  const NavItem({
    required this.id,
    required this.label,
    required this.icon,
    required this.capability,
    required this.actors,
    this.available = false,
    this.comingIn = 'a later sprint',
  });

  final String id;
  final String label;
  final IconData icon;

  final String capability;

  final Set<Actor> actors;


  final bool available;
  final String comingIn;
}

const navItems = <NavItem>[
  NavItem(
    id: 'structure',
    label: 'University structure',
    icon: Icons.account_tree_outlined,
    capability: 'MANAGE_STRUCTURE',
    actors: {Actor.universityAdmin},
    comingIn: 'Sprint 3',
  ),
  NavItem(
    id: 'users',
    label: 'Users and roles',
    icon: Icons.people_outline,
    capability: 'MANAGE_USERS',
    actors: {Actor.universityAdmin},
    comingIn: 'Sprint 3',
  ),
  NavItem(
    id: 'responsibilities',
    label: 'Department heads and Events Supervisor',
    icon: Icons.badge_outlined,
    capability: 'APPOINT_RESPONSIBILITIES',
    actors: {Actor.universityAdmin},
    comingIn: 'Sprint 3',
  ),
  NavItem(
    id: 'courses-admin',
    label: 'Courses',
    icon: Icons.library_books_outlined,
    capability: 'MANAGE_COURSES',
    actors: {Actor.universityAdmin},
    comingIn: 'Sprint 3',
  ),
  NavItem(
    id: 'reports',
    label: 'Reports',
    icon: Icons.insights_outlined,
    capability: 'UNIVERSITY_REPORTS',
    actors: {Actor.universityAdmin},
    comingIn: 'FYP-II',
  ),
  NavItem(
    id: 'sign-in-settings',
    label: 'Sign-in settings',
    icon: Icons.lock_clock_outlined,
    capability: 'MANAGE_STRUCTURE',
    actors: {Actor.universityAdmin},
    comingIn: 'Sprint 3 (the API already exists)',
  ),
  // Teachers and students.
  NavItem(
    id: 'courses',
    label: 'My courses',
    icon: Icons.menu_book_outlined,
    capability: 'VIEW_COURSES',
    actors: {Actor.teacher, Actor.student},
    comingIn: 'Sprint 3',
  ),
  NavItem(
    id: 'materials',
    label: 'Course materials',
    icon: Icons.folder_open_outlined,
    capability: 'VIEW_MATERIALS',
    actors: {Actor.teacher, Actor.student},
    comingIn: 'Sprint 3',
  ),
  NavItem(
    id: 'attendance',
    label: 'Mark attendance',
    icon: Icons.fact_check_outlined,
    capability: 'MARK_ATTENDANCE',
    actors: {Actor.teacher},
    comingIn: 'Sprint 4',
  ),
  NavItem(
    id: 'assistant',
    label: 'AI Course Assistant',
    icon: Icons.smart_toy_outlined,
    capability: 'ASK_AI_ASSISTANT',
    actors: {Actor.student},
    comingIn: 'Sprint 4',
  ),
  NavItem(
    id: 'records',
    label: 'Attendance and portfolio',
    icon: Icons.assignment_ind_outlined,
    capability: 'VIEW_OWN_RECORDS',
    actors: {Actor.student},
    comingIn: 'Sprint 4',
  ),
  // Responsibilities (FYP-II).
  NavItem(
    id: 'department-events',
    label: 'Department events',
    icon: Icons.event_note_outlined,
    capability: 'SUBMIT_EVENTS',
    actors: {Actor.departmentHead},
    comingIn: 'FYP-II',
  ),
  NavItem(
    id: 'society-events',
    label: 'Society events',
    icon: Icons.groups_outlined,
    capability: 'SUBMIT_EVENTS',
    actors: {Actor.societyLead},
    comingIn: 'FYP-II',
  ),
  NavItem(
    id: 'event-review',
    label: 'Review events',
    icon: Icons.rule_outlined,
    capability: 'REVIEW_EVENTS',
    actors: {Actor.eventsSupervisor},
    comingIn: 'FYP-II',
  ),
  NavItem(
    id: 'check-in',
    label: 'Ticket check-in',
    icon: Icons.qr_code_scanner_outlined,
    capability: 'CHECK_IN_TICKETS',
    actors: {Actor.eventStaff},
    comingIn: 'FYP-II',
  ),
  // Everyone.
  NavItem(
    id: 'events',
    label: 'Events',
    icon: Icons.celebration_outlined,
    capability: 'REGISTER_FOR_EVENTS',
    actors: {
      Actor.universityAdmin,
      Actor.teacher,
      Actor.student,
    },
    comingIn: 'FYP-II',
  ),
];

List<NavItem> navigationFor(UserRole role, Responsibilities held) {
  final actors = actorsFor(role, held);
  return [
    for (final item in navItems)
      if (item.actors.any(actors.contains)) item,
  ];
}

NavItem? navItemFor(UserRole role, Responsibilities held, String id) {
  for (final item in navigationFor(role, held)) {
    if (item.id == id) return item;
  }
  return null;
}

String routeOf(UserRole role, NavItem item) => '${Routes.homeFor(role)}/${item.id}';

/// One tab of the bottom bar. `home` and `profile` are there for everyone; the
/// others are menu items, so a tab appears only if [navigationFor] allows it.
class RoleTab {
  const RoleTab({required this.id, required this.label, required this.icon});

  final String id;
  final String label;
  final IconData icon;
}

const homeTabId = 'home';
const profileTabId = 'profile';

const _profileTab =
    RoleTab(id: profileTabId, label: 'Profile', icon: Icons.person_outline);

const _tabs = <UserRole, List<RoleTab>>{
  UserRole.student: [
    RoleTab(id: homeTabId, label: 'Home', icon: Icons.home_outlined),
    RoleTab(id: 'courses', label: 'Courses', icon: Icons.menu_book_outlined),
    RoleTab(id: 'assistant', label: 'AI Chat', icon: Icons.auto_awesome_outlined),
    _profileTab,
  ],
  UserRole.teacher: [
    RoleTab(id: homeTabId, label: 'Home', icon: Icons.home_outlined),
    RoleTab(id: 'courses', label: 'Courses', icon: Icons.menu_book_outlined),
    RoleTab(id: 'attendance', label: 'Attendance', icon: Icons.fact_check_outlined),
    _profileTab,
  ],
  UserRole.universityAdmin: [
    RoleTab(id: homeTabId, label: 'Overview', icon: Icons.dashboard_outlined),
    RoleTab(id: 'users', label: 'Users', icon: Icons.people_outline),
    RoleTab(id: 'structure', label: 'Structure', icon: Icons.account_tree_outlined),
    _profileTab,
  ],
};

List<RoleTab> tabsFor(UserRole role, Responsibilities held) => [
      for (final tab in _tabs[role]!)
        if (tab.id == homeTabId ||
            tab.id == profileTabId ||
            navItemFor(role, held, tab.id) != null)
          tab,
    ];

/// The menu items that are not a tab; the home screen lists them under "More".
List<NavItem> moreItemsFor(UserRole role, Responsibilities held) {
  final tabIds = {for (final tab in tabsFor(role, held)) tab.id};
  return [
    for (final item in navigationFor(role, held))
      if (!tabIds.contains(item.id)) item,
  ];
}

String tabLocation(UserRole role, RoleTab tab) => switch (tab.id) {
      homeTabId => Routes.homeFor(role),
      profileTabId => Routes.profile,
      _ => '${Routes.homeFor(role)}/${tab.id}',
    };
