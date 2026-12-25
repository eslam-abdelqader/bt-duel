import 'package:material_ui/material_ui.dart';

import '../../models/game_models.dart';
import '../../services/bluetooth_service.dart';
import '../../services/match_controller.dart';
import '../../theme/app_theme.dart';
import '../widgets/arcade_background.dart';
import '../widgets/glow_button.dart';
import 'match_arena_screen.dart';

class BluetoothLobbyScreen extends StatefulWidget {
  const BluetoothLobbyScreen({super.key, required this.controller});

  final MatchController controller;

  @override
  State<BluetoothLobbyScreen> createState() => _BluetoothLobbyScreenState();
}

class _BluetoothLobbyScreenState extends State<BluetoothLobbyScreen> {
  BlePermissionStatus? _permStatus;
  bool _checkingPerms = true;
  bool _navigatedToMatch = false;

  MatchController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.addListener(_onControllerChanged);
    _checkPermissions();
  }

  @override
  void dispose() {
    c.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    if (c.errorBanner != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(c.errorBanner!)),
      );
      c.clearError();
    }
    // Auto-enter arena when match starts (especially for Guest receiving matchStart!)
    if (!_navigatedToMatch &&
        (c.phase == MatchPhase.countdown || c.phase == MatchPhase.playing)) {
      _navigatedToMatch = true;
      Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => MatchArenaScreen(controller: c),
        ),
      ).then((_) {
        _navigatedToMatch = false;
      });
    }
  }

  Future<void> _checkPermissions() async {
    setState(() => _checkingPerms = true);
    final status = await c.ble.checkPermissions();
    if (!mounted) return;
    setState(() {
      _permStatus = status;
      _checkingPerms = false;
    });
  }

  Future<void> _ensurePermissionsThen(VoidCallback action) async {
    var status = await c.ble.checkPermissions();
    if (!status.supported) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('جهازك لا يدعم البلوتوث منخفض الطاقة (BLE)')),
      );
      return;
    }
    if (!status.granted) {
      final granted = await c.ble.requestPermissions();
      if (!granted) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('يجب السماح بإذن البلوتوث للعب بين الجهازين')),
        );
        return;
      }
      status = await c.ble.checkPermissions();
    }
    if (!mounted) return;
    setState(() => _permStatus = status);
    if (!status.bluetoothOn) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('من فضلك شغّل البلوتوث من إعدادات الموبايل الأول')),
      );
      return;
    }
    action();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && c.phase == MatchPhase.idle) {
          c.disconnectBluetooth();
        }
      },
      child: AnimatedBuilder(
        animation: c,
        builder: (context, _) {
          final isConnected = c.bleState == BleConnectionState.connected;
          return Scaffold(
            appBar: AppBar(
              title: const Text(
                'غرفة البلوتوث',
                style: TextStyle(fontWeight: FontWeight.w900),
              ),
              leading: IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () {
                  c.disconnectBluetooth();
                  Navigator.pop(context);
                },
              ),
            ),
            body: ArcadeBackground(
              child: SafeArea(
                child: _checkingPerms
                    ? const Center(child: CircularProgressIndicator(color: AppColors.p1))
                    : Padding(
                        padding: const EdgeInsets.all(20),
                        child: isConnected
                            ? _buildConnectedLobby()
                            : _buildDiscoveryView(),
                      ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildDiscoveryView() {
    final perm = _permStatus;
    final state = c.bleState;
    final isBusy = state == BleConnectionState.hosting ||
        state == BleConnectionState.scanning ||
        state == BleConnectionState.connecting;

    return ListView(
      children: [
        if (perm != null && (!perm.supported || !perm.granted || !perm.bluetoothOn))
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.amber.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.amber.withValues(alpha: 0.6)),
            ),
            child: Row(
              children: [
                const Icon(Icons.warning_amber_rounded, color: AppColors.amber, size: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    !perm.supported
                        ? 'هذا الجهاز لا يدعم BLE — يمكنك اللعب في وضع "نفس الجهاز" أو "ضد البوت".'
                        : (!perm.granted
                            ? 'اسمح للتطبيق بالوصول إلى البلوتوث لاكتشاف جهاز خصمك.'
                            : 'البلوتوث مغلق حالياً، شغّله ثم اضغط تحديث.'),
                    style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    if (perm.supported && !perm.granted) {
                      await c.ble.requestPermissions();
                    }
                    await _checkPermissions();
                  },
                  child: Text(
                    !perm.granted ? 'سماح' : 'تحديث',
                    style: const TextStyle(color: AppColors.amber, fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
          ),

        // Host & Join Action Cards
        Row(
          children: [
            Expanded(
              child: _RoleCard(
                title: 'إنشاء غرفة',
                subtitle: 'استضف التحدي وانتظر صاحبك',
                icon: Icons.wifi_tethering_rounded,
                accent: AppColors.p1,
                active: state == BleConnectionState.hosting,
                onTap: () => _ensurePermissionsThen(c.startHostingRoom),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _RoleCard(
                title: 'انضمام لغرفة',
                subtitle: 'ابحث عن غرفة قريبة واتصل',
                icon: Icons.radar_rounded,
                accent: AppColors.p2,
                active: state == BleConnectionState.scanning,
                onTap: () => _ensurePermissionsThen(c.startScanningRooms),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),

        // Live status indicator
        if (isBusy) ...[
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.bgCard,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: (state == BleConnectionState.hosting ? AppColors.p1 : AppColors.p2)
                    .withValues(alpha: 0.6),
              ),
            ),
            child: Column(
              children: [
                SizedBox(
                  width: 44,
                  height: 44,
                  child: CircularProgressIndicator(
                    strokeWidth: 3.5,
                    color: state == BleConnectionState.hosting ? AppColors.p1 : AppColors.p2,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  c.bleStatusMessage.isEmpty
                      ? (state == BleConnectionState.hosting
                          ? 'في انتظار انضمام خصمك...'
                          : 'جاري البحث عن غرف قريبة...')
                      : c.bleStatusMessage,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                TextButton.icon(
                  onPressed: c.disconnectBluetooth,
                  icon: const Icon(Icons.stop_circle_outlined, color: AppColors.danger, size: 18),
                  label: const Text('إلغاء', style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.w800)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
        ],

        // Discovered nearby rooms
        if (state == BleConnectionState.scanning || c.discoveredPeers.isNotEmpty) ...[
          const Text(
            'الأجهزة المكتشفة القريبة',
            style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          if (c.discoveredPeers.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: AppColors.bgCard.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.borderSubtle),
              ),
              child: const Text(
                'تأكد إن الجهاز التاني فاتح التطبيق وضغط "إنشاء غرفة" وقريب منك.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
            )
          else
            ...c.discoveredPeers.map((peer) {
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: AppColors.bgCard,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.p2.withValues(alpha: 0.5)),
                ),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  leading: CircleAvatar(
                    backgroundColor: AppColors.p2.withValues(alpha: 0.18),
                    child: const Icon(Icons.smartphone_rounded, color: AppColors.p2),
                  ),
                  title: Text(
                    peer.name,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                  ),
                  subtitle: Text(
                    'إشارة: ${peer.signalLabel} (${peer.rssi} dBm)',
                    style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                  ),
                  trailing: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.p2,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => c.connectToPeer(peer),
                    child: const Text('اتصال', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              );
            }),
        ],

        const SizedBox(height: 18),
        // Quick instructions card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.bgCard.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.borderSubtle),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'كيف تلعب بالبلوتوث؟',
                style: TextStyle(color: AppColors.p1, fontWeight: FontWeight.w800, fontSize: 14),
              ),
              SizedBox(height: 8),
              Text(
                '1. شغّل البلوتوث في الجهازين (لا يشترط إنترنت أو إقران مسبق).\n'
                '2. جهاز واحد يضغط "إنشاء غرفة".\n'
                '3. الجهاز التاني يضغط "انضمام لغرفة" ويختار اسم صاحبك.\n'
                '4. اختاروا الجولات واضغطوا "جاهز" وابدأوا التحدي!',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  height: 1.65,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildConnectedLobby() {
    final canStart = c.isHost && c.remoteReady && c.localReady;
    return ListView(
      children: [
        // Connection header badge
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.emerald.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.emerald),
          ),
          child: Row(
            children: [
              const Icon(Icons.bluetooth_connected_rounded, color: AppColors.emerald),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'متصل بالبلوتوث وجاهز للتحدي!',
                  style: TextStyle(color: AppColors.emerald, fontWeight: FontWeight.w800),
                ),
              ),
              if (c.pingMs != null)
                Text(
                  '${c.pingMs} ms',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12),
                ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // Players Versus Card
        Row(
          children: [
            Expanded(
              child: _LobbyPlayerTile(
                name: c.hostDisplayName,
                roleLabel: c.isHost ? 'أنت (المضيف)' : 'المضيف',
                ready: c.isHost ? c.localReady : c.remoteReady,
                color: AppColors.p1,
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 10),
              child: Text(
                'VS',
                style: TextStyle(
                  color: AppColors.gold,
                  fontWeight: FontWeight.w900,
                  fontSize: 22,
                ),
              ),
            ),
            Expanded(
              child: _LobbyPlayerTile(
                name: c.guestDisplayName,
                roleLabel: c.isGuest ? 'أنت (المتحدي)' : 'المتحدي',
                ready: c.isGuest ? c.localReady : c.remoteReady,
                color: AppColors.p2,
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),

        // Match configuration (editable by Host, visible to Guest)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.bgCard,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                c.isHost ? 'إعدادات البطولة' : 'إعدادات المضيف',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15),
              ),
              const SizedBox(height: 12),
              const Text(
                'أول لاعب يفوز بـ:',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 8),
              Row(
                children: [2, 3, 4, 5].map((wins) {
                  final selected = c.targetWins == wins;
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: ChoiceChip(
                        label: Text('$wins جولات'),
                        selected: selected,
                        onSelected: c.isHost ? (_) => c.setTargetWins(wins) : null,
                        selectedColor: AppColors.p1,
                        backgroundColor: AppColors.bgCardAlt,
                        labelStyle: TextStyle(
                          color: selected ? AppColors.bgDeep : Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              const Text(
                'الألعاب المشمولة:',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: MiniGameType.values.map((g) {
                  final included = c.playlist.contains(g);
                  return FilterChip(
                    label: Text('${g.emoji} ${g.title}'),
                    selected: included,
                    onSelected: c.isHost ? (_) => c.toggleGameInPlaylist(g) : null,
                    selectedColor: g.accent.withValues(alpha: 0.25),
                    checkmarkColor: g.accent,
                    backgroundColor: AppColors.bgCardAlt,
                    side: BorderSide(color: included ? g.accent : AppColors.borderSubtle),
                    labelStyle: TextStyle(
                      color: included ? Colors.white : AppColors.textMuted,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),

        // Ready & Start Controls
        GlowButton(
          label: c.localReady ? 'جاهز ✓ (اضغط للإلغاء)' : 'أنا جاهز للتحدي!',
          icon: c.localReady ? Icons.check_circle_rounded : Icons.thumb_up_rounded,
          color: c.localReady ? AppColors.emerald : AppColors.p2,
          outlined: c.localReady,
          onPressed: c.toggleReady,
        ),
        const SizedBox(height: 12),
        if (c.isHost)
          GlowButton(
            label: canStart ? 'ابدأ المبارزة الآن!' : 'في انتظار استعداد اللاعبين...',
            icon: Icons.play_arrow_rounded,
            color: AppColors.gold,
            onPressed: canStart ? () => c.startMatch(mode: PlayMode.bluetooth) : null,
          )
        else
          const Center(
            child: Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'المضيف سيبدأ المباراة فور استعدادكما...',
                style: TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w600),
              ),
            ),
          ),
      ],
    );
  }
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.active,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: active ? accent.withValues(alpha: 0.16) : AppColors.bgCard,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: active ? accent : accent.withValues(alpha: 0.45),
            width: active ? 2.2 : 1.2,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: accent, size: 32),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: const TextStyle(color: AppColors.textSecondary, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

class _LobbyPlayerTile extends StatelessWidget {
  const _LobbyPlayerTile({
    required this.name,
    required this.roleLabel,
    required this.ready,
    required this.color,
  });

  final String name;
  final String roleLabel;
  final bool ready;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.bgCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: ready ? AppColors.emerald : color.withValues(alpha: 0.5), width: 1.8),
      ),
      child: Column(
        children: [
          CircleAvatar(
            radius: 26,
            backgroundColor: color.withValues(alpha: 0.2),
            child: Icon(
              ready ? Icons.check_rounded : Icons.person_rounded,
              color: ready ? AppColors.emerald : color,
              size: 28,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14),
          ),
          Text(
            roleLabel,
            style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: (ready ? AppColors.emerald : AppColors.textMuted).withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              ready ? 'جاهز ✓' : 'منتظر...',
              style: TextStyle(
                color: ready ? AppColors.emerald : AppColors.textSecondary,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
