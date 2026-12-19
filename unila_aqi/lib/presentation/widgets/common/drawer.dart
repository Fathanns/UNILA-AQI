import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../presentation/providers/auth_provider.dart';
import '../../../core/constants/colors.dart';

class AppDrawer extends StatelessWidget {
  final bool isAdmin;
  final VoidCallback? onDashboardTap;
  final VoidCallback? onBuildingsTap;
  final VoidCallback? onRoomsTap;
  final VoidCallback? onDevicesTap;
  final VoidCallback? onAdminUsersTap;
  final VoidCallback? onProfileTap;
  final VoidCallback? onPreferencesTap;
  final VoidCallback? onLogoutTap;
  final VoidCallback? onHelpTap;

  const AppDrawer({
    super.key,
    required this.isAdmin,
    this.onDashboardTap,
    this.onBuildingsTap,
    this.onRoomsTap,
    this.onDevicesTap,
    this.onAdminUsersTap,
    this.onProfileTap,
    this.onPreferencesTap,
    this.onLogoutTap,
    this.onHelpTap,
  });

  @override
  Widget build(BuildContext context) {
    final authProvider = Provider.of<AuthProvider>(context);
    final currentUser = authProvider.currentUser;
    final isSuperAdmin = authProvider.isSuperAdmin;
    final hasProfileWarning = authProvider.hasProfileSecurityWarning;

    return Drawer(
      child: Column(
        children: [
          // Header
          Container(
            padding: const EdgeInsets.fromLTRB(16, 48, 16, 24),
            decoration: BoxDecoration(
              gradient: AppColors.primaryGradient,
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withOpacity(0.25),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              children: [
                Container(
                  width: 100,
                  height: 100,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.2),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withOpacity(0.5),
                      width: 3,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(8.0),
                    child: Image.asset(
                      'assets/images/logo_unila.png',
                      width: 104,
                      height: 104,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'JTE Air Quality Index',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontFamily: 'Inter',
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
          // User Info
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(
              color: AppColors.surface,
              border: Border(
                bottom: BorderSide(color: AppColors.border),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    isAdmin ? Icons.admin_panel_settings : Icons.person,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ((currentUser?['name'] ?? '').toString().trim().isNotEmpty
                            ? currentUser!['name'].toString().trim()
                            : (currentUser?['username'] ?? (isAdmin ? 'Admin' : 'Pengunjung'))),
                        softWrap: true,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isSuperAdmin
                            ? 'Super Admin'
                            : (isAdmin ? 'Administrator' : 'Pengunjung'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: isSuperAdmin
                              ? AppColors.primary
                              : Colors.grey[600],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // Menu Items
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                _buildMenuItem(
                  icon: Icons.dashboard,
                  label: 'DASHBOARD',
                  onTap: onDashboardTap,
                ),
                if (isAdmin) ...[
                  const Divider(indent: 16, endIndent: 16),
                  _buildMenuItem(
                    icon: Icons.location_city,
                    label: 'KELOLA GEDUNG',
                    onTap: onBuildingsTap,
                  ),
                  _buildMenuItem(
                    icon: Icons.meeting_room,
                    label: 'KELOLA RUANGAN',
                    onTap: onRoomsTap,
                  ),
                  _buildMenuItem(
                    icon: Icons.sensors,
                    label: 'KELOLA DEVICE IOT',
                    onTap: onDevicesTap,
                  ),
                  if (isSuperAdmin)
                    _buildMenuItem(
                      icon: Icons.manage_accounts,
                      label: 'KELOLA ADMIN',
                      onTap: onAdminUsersTap,
                    ),
                  _buildMenuItem(
                    icon: Icons.person,
                    label: 'EDIT PROFILE',
                    onTap: onProfileTap,
                    trailing: hasProfileWarning
                        ? Tooltip(
                            message: 'Ada peringatan keamanan akun',
                            child: Container(
                              width: 22,
                              height: 22,
                              decoration: const BoxDecoration(
                                color: Color(0xFFD97706),
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: const Text(
                                '!',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  height: 1,
                                  fontFamily: 'Inter',
                                ),
                              ),
                            ),
                          )
                        : null,
                  ),
                ],
                const Divider(indent: 16, endIndent: 16),
                _buildMenuItem(
                  icon: Icons.tune_rounded,
                  label: 'PREFERENSI',
                  onTap: onPreferencesTap,
                ),
                _buildMenuItem(
                  icon: Icons.help_outline,
                  label: 'BANTUAN & INFORMASI',
                  onTap: onHelpTap,
                ),
              ],
            ),
          ),

          // Logout Button
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(
              border: Border(
                top: BorderSide(color: AppColors.border),
              ),
            ),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: onLogoutTap,
                icon: const Icon(Icons.logout),
                label: const Text('LOGOUT'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.error,
                  side: const BorderSide(color: AppColors.error),
                ),
              ),
            ),
          ),
          // Version Info
          Padding(
            padding: const EdgeInsets.only(
              top: 8,
              bottom: 32,
              left: 16,
              right: 16,
            ),
            child: Center(
              child: Text(
                'v 1.0.0',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey[600],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMenuItem({
    required IconData icon,
    required String label,
    VoidCallback? onTap,
    Widget? trailing,
  }) {
    return ListTile(
      leading: Icon(icon),
      title: Text(
        label,
        style: const TextStyle(
          fontWeight: FontWeight.w500,
        ),
      ),
      trailing: trailing,
      onTap: onTap,
      enableFeedback: false,
    );
  }
}