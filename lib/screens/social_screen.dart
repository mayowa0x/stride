import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class SocialScreen extends StatefulWidget {
  const SocialScreen({super.key});

  @override
  State<SocialScreen> createState() => _SocialScreenState();
}

class _SocialScreenState extends State<SocialScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  final _search = TextEditingController();
  final _challengeName = TextEditingController();
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _searchResults = [];
  bool _searching = false;
  String? _message;

  User get _user => FirebaseAuth.instance.currentUser!;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabs.dispose();
    _search.dispose();
    _challengeName.dispose();
    super.dispose();
  }

  Future<void> _searchUsers() async {
    final query = _search.text.trim().toLowerCase();
    if (query.isEmpty) return;
    setState(() {
      _searching = true;
      _message = null;
    });
    try {
      final result = await FirebaseFirestore.instance
          .collection('users')
          .where('email', isEqualTo: query)
          .limit(10)
          .get();
      setState(() {
        _searchResults = result.docs
            .where((document) => document.id != _user.uid)
            .toList();
        if (_searchResults.isEmpty) _message = 'No Stride user found.';
      });
    } catch (_) {
      setState(() => _message = 'Could not search right now.');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _sendRequest(String recipientId) async {
    final requestId = '${_user.uid}_$recipientId';
    final requestRef = FirebaseFirestore.instance
        .collection('friendRequests')
        .doc(requestId);
    final existing = await requestRef.get();
    if (existing.exists) {
      setState(() => _message = 'Friend request is already pending.');
      return;
    }
    await requestRef.set({
      'senderId': _user.uid,
      'senderEmail': _user.email?.toLowerCase(),
      'senderName':
          _user.displayName ?? _user.email?.split('@').first ?? 'Stride user',
      'recipientId': recipientId,
      'status': 'pending',
      'createdAt': FieldValue.serverTimestamp(),
    });
    setState(() => _message = 'Friend request sent.');
  }

  Future<void> _acceptRequest(
    QueryDocumentSnapshot<Map<String, dynamic>> request,
  ) async {
    final data = request.data();
    final senderId = data['senderId'] as String;
    final senderName = data['senderName'] as String? ?? 'Stride friend';
    final batch = FirebaseFirestore.instance.batch();
    batch.set(
      FirebaseFirestore.instance
          .collection('users')
          .doc(_user.uid)
          .collection('friends')
          .doc(senderId),
      {'addedAt': FieldValue.serverTimestamp(), 'displayName': senderName},
      SetOptions(merge: true),
    );
    batch.set(
      FirebaseFirestore.instance
          .collection('users')
          .doc(senderId)
          .collection('friends')
          .doc(_user.uid),
      {
        'addedAt': FieldValue.serverTimestamp(),
        'displayName':
            _user.displayName ??
            _user.email?.split('@').first ??
            'Stride friend',
      },
      SetOptions(merge: true),
    );
    batch.delete(request.reference);
    await batch.commit();
  }

  Future<void> _createChallenge() async {
    final name = _challengeName.text.trim();
    if (name.isEmpty) return;
    final now = DateTime.now();
    await FirebaseFirestore.instance.collection('challenges').add({
      'name': name,
      'ownerId': _user.uid,
      'ownerName':
          _user.displayName ?? _user.email?.split('@').first ?? 'Stride user',
      'targetSteps': 50000,
      'startsAt': Timestamp.fromDate(now),
      'endsAt': Timestamp.fromDate(now.add(const Duration(days: 7))),
      'participants': [
        {
          'uid': _user.uid,
          'name':
              _user.displayName ??
              _user.email?.split('@').first ??
              'Stride user',
          'steps': 0,
        },
      ],
      'createdAt': FieldValue.serverTimestamp(),
    });
    _challengeName.clear();
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Challenge created')));
    }
  }

  Future<void> _joinChallenge(
    QueryDocumentSnapshot<Map<String, dynamic>> challenge,
  ) async {
    await FirebaseFirestore.instance
        .collection('challenges')
        .doc(challenge.id)
        .update({
          'participants': FieldValue.arrayUnion([
            {
              'uid': _user.uid,
              'name':
                  _user.displayName ??
                  _user.email?.split('@').first ??
                  'Stride user',
              'steps': 0,
            },
          ]),
        });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text(
          'Community',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: const Color(0xFF6EE7A8),
          indicatorSize: TabBarIndicatorSize.label,
          tabs: const [
            Tab(text: 'Friends'),
            Tab(text: 'Requests'),
            Tab(text: 'Challenges'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _FriendsTab(
            searchController: _search,
            searching: _searching,
            message: _message,
            searchResults: _searchResults,
            onSearch: _searchUsers,
            onSendRequest: _sendRequest,
          ),
          _RequestsTab(onAccept: _acceptRequest),
          _ChallengesTab(
            challengeNameController: _challengeName,
            onCreate: _createChallenge,
            onJoin: _joinChallenge,
          ),
        ],
      ),
    );
  }
}

class _FriendsTab extends StatelessWidget {
  const _FriendsTab({
    required this.searchController,
    required this.searching,
    required this.message,
    required this.searchResults,
    required this.onSearch,
    required this.onSendRequest,
  });

  final TextEditingController searchController;
  final bool searching;
  final String? message;
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> searchResults;
  final Future<void> Function() onSearch;
  final Future<void> Function(String) onSendRequest;

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        TextField(
          controller: searchController,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => onSearch(),
          decoration: InputDecoration(
            hintText: 'Find a friend by email',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: IconButton(
              onPressed: searching ? null : onSearch,
              icon: const Icon(Icons.arrow_forward_rounded),
            ),
          ),
        ),
        if (message != null) ...[
          const SizedBox(height: 12),
          Text(message!, style: const TextStyle(color: Colors.white54)),
        ],
        if (searching)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
        for (final result in searchResults)
          Card(
            color: const Color(0xFF151B2E),
            margin: const EdgeInsets.only(top: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: Colors.white10),
            ),
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: Color(0xFF1B2A42),
                child: Icon(Icons.person_rounded),
              ),
              title: Text(
                result.data()['displayName'] as String? ?? 'Stride user',
              ),
              subtitle: Text(result.data()['email'] as String? ?? ''),
              trailing: IconButton(
                tooltip: 'Send friend request',
                onPressed: () => onSendRequest(result.id),
                icon: const Icon(
                  Icons.person_add_alt_1_rounded,
                  color: Color(0xFF6EE7A8),
                ),
              ),
            ),
          ),
        const SizedBox(height: 20),
        const Text(
          'Your friends',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        if (user != null)
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance
                .collection('users')
                .doc(user.uid)
                .collection('friends')
                .snapshots(),
            builder: (context, snapshot) {
              final friends = snapshot.data?.docs ?? [];
              if (friends.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    'No friends yet. Search for someone to get started.',
                    style: TextStyle(color: Colors.white54),
                  ),
                );
              }
              return Column(
                children: friends
                    .map(
                      (friend) =>
                          FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                            future: FirebaseFirestore.instance
                                .collection('users')
                                .doc(friend.id)
                                .get(),
                            builder: (context, profile) {
                              final name =
                                  profile.data?.data()?['displayName']
                                      as String?;
                              return Card(
                                color: const Color(0xFF151B2E),
                                margin: const EdgeInsets.only(top: 8),
                                child: ListTile(
                                  leading: const CircleAvatar(
                                    child: Icon(Icons.person_rounded),
                                  ),
                                  title: Text(name ?? 'Stride friend'),
                                ),
                              );
                            },
                          ),
                    )
                    .toList(),
              );
            },
          ),
      ],
    );
  }
}

class _RequestsTab extends StatelessWidget {
  const _RequestsTab({required this.onAccept});

  final Future<void> Function(QueryDocumentSnapshot<Map<String, dynamic>>)
  onAccept;

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return const SizedBox.shrink();
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('friendRequests')
          .where('recipientId', isEqualTo: user.uid)
          .where('status', isEqualTo: 'pending')
          .snapshots(),
      builder: (context, snapshot) {
        final requests = snapshot.data?.docs ?? [];
        if (requests.isEmpty) {
          return const Center(
            child: Text(
              'No pending friend requests',
              style: TextStyle(color: Colors.white54),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.all(20),
          children: requests
              .map(
                (request) => Card(
                  color: const Color(0xFF151B2E),
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    leading: const CircleAvatar(
                      child: Icon(Icons.person_add_rounded),
                    ),
                    title: Text(
                      request.data()['senderName'] as String? ?? 'Stride user',
                    ),
                    trailing: FilledButton(
                      onPressed: () async => onAccept(request),
                      child: const Text('Accept'),
                    ),
                  ),
                ),
              )
              .toList(),
        );
      },
    );
  }
}

class _ChallengesTab extends StatelessWidget {
  const _ChallengesTab({
    required this.challengeNameController,
    required this.onCreate,
    required this.onJoin,
  });

  final TextEditingController challengeNameController;
  final Future<void> Function() onCreate;
  final Future<void> Function(QueryDocumentSnapshot<Map<String, dynamic>>)
  onJoin;

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        TextField(
          controller: challengeNameController,
          decoration: const InputDecoration(
            hintText: 'Challenge name',
            prefixIcon: Icon(Icons.emoji_events_outlined),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: onCreate,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Create 50K step challenge'),
        ),
        const SizedBox(height: 20),
        const Text(
          'Active challenges',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('challenges')
              .orderBy('createdAt', descending: true)
              .limit(20)
              .snapshots(),
          builder: (context, snapshot) {
            final challenges = snapshot.data?.docs ?? [];
            if (challenges.isEmpty) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Text(
                  'No challenges yet. Create the first one.',
                  style: TextStyle(color: Colors.white54),
                ),
              );
            }
            return Column(
              children: challenges.map((challenge) {
                final data = challenge.data();
                final participants =
                    (data['participants'] as List<dynamic>? ?? []);
                final joined =
                    user != null &&
                    participants.any(
                      (participant) =>
                          participant is Map && participant['uid'] == user.uid,
                    );
                final rankings = participants.whereType<Map>().toList()
                  ..sort(
                    (a, b) => ((b['steps'] as num?)?.toInt() ?? 0).compareTo(
                      (a['steps'] as num?)?.toInt() ?? 0,
                    ),
                  );

                return Card(
                  color: const Color(0xFF151B2E),
                  margin: const EdgeInsets.only(bottom: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(color: Colors.white10),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 42,
                              height: 42,
                              decoration: const BoxDecoration(
                                color: Color(0xFF1B2A42),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.emoji_events_rounded,
                                color: Color(0xFFFFB86B),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    data['name'] as String? ?? 'Challenge',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    '${(data['targetSteps'] as num?)?.toInt() ?? 50000} steps',
                                    style: const TextStyle(
                                      color: Colors.white54,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            TextButton(
                              onPressed: joined
                                  ? null
                                  : () => onJoin(challenge),
                              child: Text(joined ? 'Joined' : 'Join'),
                            ),
                          ],
                        ),
                        if (rankings.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          for (
                            var index = 0;
                            index < rankings.length && index < 3;
                            index++
                          )
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 24,
                                    child: Text(
                                      '${index + 1}',
                                      style: const TextStyle(
                                        color: Colors.white54,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: Text(
                                      rankings[index]['name'] as String? ??
                                          'Stride user',
                                    ),
                                  ),
                                  Text(
                                    '${(rankings[index]['steps'] as num?)?.toInt() ?? 0} steps',
                                    style: const TextStyle(
                                      color: Color(0xFF6EE7A8),
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                );
              }).toList(),
            );
          },
        ),
      ],
    );
  }
}
