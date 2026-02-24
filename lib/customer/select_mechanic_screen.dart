import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../theme/roadaid_colors.dart';

/// Screen for customers to select a specific mechanic for their service request
/// Mechanics are sorted by highest rating first
class SelectMechanicScreen extends StatefulWidget {
  final double pickupLatitude;
  final double pickupLongitude;
  final Map<String, dynamic>? serviceRequestData;
  final double maxDistanceKm;

  const SelectMechanicScreen({
    Key? key,
    required this.pickupLatitude,
    required this.pickupLongitude,
    this.serviceRequestData,
    this.maxDistanceKm = 50.0,
  }) : super(key: key);

  @override
  State<SelectMechanicScreen> createState() => _SelectMechanicScreenState();
}

class _SelectMechanicScreenState extends State<SelectMechanicScreen> {
  final _supabase = Supabase.instance.client;
  
  List<Map<String, dynamic>> _mechanics = [];
  bool _isLoading = true;
  String? _errorMessage;
  Map<String, dynamic>? _selectedMechanic;

  @override
  void initState() {
    super.initState();
    _loadAvailableMechanics();
  }

  Future<void> _loadAvailableMechanics() async {
    try {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });

      print('🔍 [CUSTOMER] Loading mechanics list...');

      // Call the database function to get available mechanics sorted by rating
      final response = await _supabase.rpc(
        'get_available_mechanics',
        params: {
          'p_customer_lat': widget.pickupLatitude,
          'p_customer_lng': widget.pickupLongitude,
          'p_max_distance_km': widget.maxDistanceKm,
        },
      );

      print('📦 [CUSTOMER] Received ${(response as List?)?.length ?? 0} mechanics');
      
      // Debug: Print each mechanic's availability status
      if (response != null) {
        for (var mechanic in response) {
          final name = '${mechanic['first_name']} ${mechanic['last_name']}';
          final isAvailable = mechanic['is_available'] ?? false;
          print('   ${isAvailable ? "🟢" : "⚫"} $name: is_available=$isAvailable');
        }
      }

      if (mounted) {
        setState(() {
          _mechanics = List<Map<String, dynamic>>.from(response ?? []);
          _isLoading = false;
        });

        if (_mechanics.isEmpty) {
          setState(() {
            _errorMessage = 'No available mechanics found in your area';
          });
        }
      }
    } catch (e) {
      print('❌ Error loading mechanics: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Failed to load mechanics: $e';
        });
      }
    }
  }

  Future<void> _selectMechanic(Map<String, dynamic> mechanic) async {
    // Check if mechanic is available (online)
    final isAvailable = mechanic['is_available'] ?? false;
    if (!isAvailable) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This mechanic is currently offline and cannot accept requests'),
          backgroundColor: Colors.orange,
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    // Check if mechanic is banned
    final isBanned = mechanic['is_banned'] ?? false;
    if (isBanned) {
      _showBannedMechanicDialog(mechanic);
      return;
    }

    setState(() {
      _selectedMechanic = mechanic;
    });

    // Show confirmation dialog
    final confirmed = await _showConfirmationDialog(mechanic);
    
    if (confirmed == true) {
      _createDirectRequest(mechanic);
    } else {
      setState(() {
        _selectedMechanic = null;
      });
    }
  }

  Future<bool?> _showConfirmationDialog(Map<String, dynamic> mechanic) {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm Mechanic Selection'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Send service request to:',
              style: TextStyle(
                color: Colors.grey[600],
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              mechanic['full_name'] ?? 'Unknown',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
            _buildInfoRow(
              Icons.star,
              'Total Stars',
              '${((mechanic['rating'] ?? 0.0) * (mechanic['total_reviews'] ?? 0)).toInt()}⭐ (${mechanic['total_reviews'] ?? 0} reviews)',
            ),
            const SizedBox(height: 8),
            _buildInfoRow(
              Icons.location_on,
              'Distance',
              '${mechanic['distance_km']?.toStringAsFixed(1) ?? '0.0'} km away',
            ),
            const SizedBox(height: 16),
            Text(
              'This request will be sent ONLY to this mechanic.',
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey[600],
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: RoadAidColors.primary,
            ),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
  }

  void _showBannedMechanicDialog(Map<String, dynamic> mechanic) {
    final banUntil = mechanic['ban_until'];
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Mechanic Unavailable'),
        content: Text(
          'This mechanic is currently unavailable and cannot accept requests.\n\n'
          'Available again: ${banUntil != null ? DateTime.parse(banUntil).toLocal().toString() : 'Soon'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _createDirectRequest(Map<String, dynamic> mechanic) async {
    try {
      // Show loading dialog
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => const Center(
          child: CircularProgressIndicator(),
        ),
      );

      final customerId = _supabase.auth.currentUser?.id;
      if (customerId == null) {
        throw Exception('Not authenticated');
      }

      // Prepare request data
      final requestData = {
        'title': widget.serviceRequestData?['title'] ?? 'Service Request',
        'description': widget.serviceRequestData?['description'] ?? '',
        'pickup_latitude': widget.pickupLatitude,
        'pickup_longitude': widget.pickupLongitude,
        'pickup_address': widget.serviceRequestData?['pickup_address'] ?? '',
        'vehicle_id': widget.serviceRequestData?['vehicle_id'],
        'category_id': widget.serviceRequestData?['category_id'],
        'service_type': widget.serviceRequestData?['service_type'] ?? 'general',
        'priority': widget.serviceRequestData?['priority'] ?? 'normal',
        'is_emergency': widget.serviceRequestData?['is_emergency'] ?? false,
      };

      // Call the database function to create direct mechanic request
      final response = await _supabase.rpc(
        'create_direct_mechanic_request',
        params: {
          'p_customer_id': customerId,
          'p_mechanic_id': mechanic['user_id'],
          'p_request_data': requestData,
        },
      );

      // Close loading dialog
      if (mounted) Navigator.pop(context);

      if (response['success'] == true) {
        // Success
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Request sent to ${mechanic['full_name']}'),
              backgroundColor: Colors.green,
            ),
          );
          
          // Return to previous screen with success result
          Navigator.pop(context, {
            'success': true,
            'request_id': response['request_id'],
            'mechanic': mechanic,
          });
        }
      } else {
        // Error from database
        throw Exception(response['message'] ?? 'Failed to create request');
      }
    } catch (e) {
      print('❌ Error creating request: $e');
      
      // Close loading dialog if still open
      if (mounted && Navigator.canPop(context)) {
        Navigator.pop(context);
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to create request: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Widget _buildInfoRow(IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, size: 16, color: RoadAidColors.primary),
        const SizedBox(width: 8),
        Text(
          '$label: ',
          style: TextStyle(
            fontSize: 14,
            color: Colors.grey[600],
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Select Mechanic',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: RoadAidColors.primary,
        iconTheme: const IconThemeData(color: Colors.white),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadAvailableMechanics,
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.error_outline,
                size: 64,
                color: Colors.grey[400],
              ),
              const SizedBox(height: 16),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  color: Colors.grey[600],
                ),
              ),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: _loadAvailableMechanics,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: RoadAidColors.primary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_mechanics.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.person_search,
                size: 64,
                color: Colors.grey[400],
              ),
              const SizedBox(height: 16),
              Text(
                'No mechanics available in your area',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  color: Colors.grey[600],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Try increasing the search radius or try again later',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: Colors.grey[500],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadAvailableMechanics,
      child: Column(
        children: [
          // Header with count and sort info
          Container(
            padding: const EdgeInsets.all(16),
            color: Colors.grey[100],
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.info_outline, size: 20, color: Colors.grey[600]),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${_mechanics.length} mechanic${_mechanics.length != 1 ? 's' : ''} found • Sorted by availability & rating',
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.grey[700],
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const SizedBox(width: 28),
                    Expanded(
                      child: Text(
                        '🟢 Available = Online & accepting requests\n⚫ Offline = Not accepting requests (cannot select)',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey[600],
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          
          // Mechanics list
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _mechanics.length,
              itemBuilder: (context, index) {
                final mechanic = _mechanics[index];
                return _buildMechanicCard(mechanic, index);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMechanicCard(Map<String, dynamic> mechanic, int index) {
    final rating = mechanic['rating'] ?? 0.0;
    final totalReviews = mechanic['total_reviews'] ?? 0;
    final distance = mechanic['distance_km'] ?? 0.0;
    final isAvailable = mechanic['is_available'] ?? false;
    final isBanned = mechanic['is_banned'] ?? false;
    final declineCount = mechanic['decline_count'] ?? 0;
    
    // Calculate total cumulative stars (rating × reviews)
    final totalStars = (rating * totalReviews).toInt();

    // Show rank badge for top 3
    final showRankBadge = index < 3;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isBanned ? Colors.red.shade200 : 
                 !isAvailable ? Colors.grey.shade300 : 
                 Colors.transparent,
          width: 2,
        ),
      ),
      elevation: 2,
      child: Opacity(
        opacity: !isAvailable || isBanned ? 0.6 : 1.0,
        child: InkWell(
          onTap: isAvailable && !isBanned ? () => _selectMechanic(mechanic) : null,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Profile Image
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.grey[300],
                      image: mechanic['profile_image_url'] != null
                          ? DecorationImage(
                              image: NetworkImage(mechanic['profile_image_url']),
                              fit: BoxFit.cover,
                            )
                          : null,
                    ),
                    child: mechanic['profile_image_url'] == null
                        ? Center(
                            child: Text(
                              (mechanic['first_name'] ?? 'M')[0].toUpperCase(),
                              style: const TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          )
                        : null,
                  ),
                  
                  const SizedBox(width: 12),
                  
                  // Mechanic Info
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            // Rank badge for top 3
                            if (showRankBadge) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: index == 0 ? Colors.amber :
                                         index == 1 ? Colors.grey[400] :
                                         Colors.orange[300],
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  '#${index + 1}',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            
                            Expanded(
                              child: Text(
                                mechanic['full_name'] ?? 'Unknown',
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        
                        const SizedBox(height: 4),
                        
                        // Total Stars (cumulative)
                        Row(
                          children: [
                            const Icon(Icons.star, size: 18, color: Colors.amber),
                            const SizedBox(width: 4),
                            Text(
                              '$totalStars⭐',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: Colors.amber,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '($totalReviews reviews)',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey[600],
                              ),
                            ),
                          ],
                        ),
                        
                        const SizedBox(height: 8),
                        
                        // Distance
                        Row(
                          children: [
                            Icon(Icons.location_on, size: 14, color: Colors.grey[600]),
                            const SizedBox(width: 4),
                            Text(
                              '${distance.toStringAsFixed(1)} km away',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey[600],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  
                  // Status indicator
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: isBanned ? Colors.red.shade100 :
                             !isAvailable ? Colors.grey.shade200 :
                             Colors.green.shade100,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      isBanned ? 'BANNED' :
                      !isAvailable ? 'OFFLINE' :
                      'AVAILABLE',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: isBanned ? Colors.red.shade700 :
                               !isAvailable ? Colors.grey.shade700 :
                               Colors.green.shade700,
                      ),
                    ),
                  ),
                ],
              ),
              
              // Warning for declined requests
              if (declineCount > 0 && !isBanned) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.orange.shade200),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.warning_amber, size: 16, color: Colors.orange[700]),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Declined $declineCount request${declineCount > 1 ? 's' : ''} recently',
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.orange[700],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              
              // Ban notice
              if (isBanned) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.red.shade200),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.block, size: 16, color: Colors.red[700]),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Temporarily unavailable due to declined requests',
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.red[700],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
    );
  }
}
