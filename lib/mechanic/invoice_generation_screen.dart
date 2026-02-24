import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/invoice.dart';
import '../services/invoice_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class InvoiceGenerationScreen extends StatefulWidget {
  final String jobId;
  final Map<String, dynamic> jobDetails;

  const InvoiceGenerationScreen({
    super.key,
    required this.jobId,
    required this.jobDetails,
  });

  @override
  State<InvoiceGenerationScreen> createState() => _InvoiceGenerationScreenState();
}

class _InvoiceGenerationScreenState extends State<InvoiceGenerationScreen> {
  final List<InvoiceItemForm> _items = [];
  final TextEditingController _notesController = TextEditingController();
  bool _isGenerating = false;
  double _taxRate = 0.0; // No tax
  
  // Shop services dropdown
  List<Map<String, dynamic>> _shopServices = [];
  bool _isLoadingServices = true;
  String? _mechanicShopId;

  @override
  void initState() {
    super.initState();
    // Load shop services - no initial empty items
    _loadMechanicShopServices();
  }
  
  Future<void> _loadMechanicShopServices() async {
    try {
      final supabase = Supabase.instance.client;
      final userId = supabase.auth.currentUser?.id;
      
      if (userId == null) {
        print('❌ No user ID found');
        setState(() => _isLoadingServices = false);
        return;
      }
      
      // Step 1: Get mechanic's shop_id directly from shop_mechanics table
      // shop_mechanics.mechanic_id references user_profiles(id) directly
      final shopMechanicResponse = await supabase
          .from('shop_mechanics')
          .select('shop_id')
          .eq('mechanic_id', userId)
          .eq('is_active', true)
          .maybeSingle();
      
      if (shopMechanicResponse == null) {
        print('⚠️ Mechanic not assigned to any shop');
        setState(() => _isLoadingServices = false);
        return;
      }
      
      _mechanicShopId = shopMechanicResponse['shop_id'] as String?;
      
      if (_mechanicShopId == null) {
        print('❌ No shop_id found for mechanic');
        setState(() => _isLoadingServices = false);
        return;
      }
      
      print('✅ Found shop: $_mechanicShopId');
      
      // Step 2: Fetch all available services from this shop with prices
      final servicesResponse = await supabase
          .from('shop_services')
          .select('id, service_name, description, base_price, custom_price, category_id')
          .eq('shop_id', _mechanicShopId!)
          .eq('is_active', true)
          .order('service_name');
      
      setState(() {
        _shopServices = List<Map<String, dynamic>>.from(servicesResponse);
        _isLoadingServices = false;
      });
      
      print('✅ Loaded ${_shopServices.length} shop services');
      
      // Show message if no services found
      if (_shopServices.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No services available in your shop. Please contact shop owner.'),
            backgroundColor: Colors.orange,
            duration: Duration(seconds: 4),
          ),
        );
      }
    } catch (e) {
      print('❌ Error loading shop services: $e');
      setState(() => _isLoadingServices = false);
      
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to load shop services: $e'),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }
  
  void _addServiceFromShop(Map<String, dynamic> service) {
    setState(() {
      final newItem = InvoiceItemForm();
      newItem.selectedType = 'labor';
      newItem.descriptionController.text = service['service_name'] ?? 'Service';
      newItem.quantityController.text = '1';
      
      // Use custom_price if available, otherwise use base_price
      final price = service['custom_price'] ?? service['base_price'] ?? 0;
      newItem.unitPriceController.text = price.toString();
      
      _items.add(newItem);
    });
    
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Added: ${service['service_name']}'),
        backgroundColor: Colors.green,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _removeItem(int index) {
    setState(() {
      _items.removeAt(index);
    });
  }

  double get _subtotal {
    return _items.fold(0.0, (sum, item) => sum + item.total);
  }

  double get _tax {
    return _subtotal * _taxRate;
  }

  double get _total {
    return _subtotal; // No tax applied
  }

  Future<void> _generateInvoice() async {
    if (_items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select at least one service from the dropdown'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    
    if (_items.any((item) => !item.isValid)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Some services have invalid data'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() => _isGenerating = true);

    try {
      final invoiceItems = _items.map((item) => InvoiceItem(
        description: item.descriptionController.text.trim(),
        quantity: int.parse(item.quantityController.text),
        unitPrice: double.parse(item.unitPriceController.text),
        total: item.total,
        type: item.selectedType,
      )).toList();

      final invoice = await InvoiceService.instance.generateInvoice(
        requestId: widget.jobId,
        items: invoiceItems,
        notes: _notesController.text.trim(),
        taxRate: _taxRate,
      );

      if (invoice != null) {
        // Send invoice immediately
        final sent = await InvoiceService.instance.sendInvoice(invoice.id);
        
        if (sent) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Invoice generated and sent to customer successfully!'),
              backgroundColor: Colors.red,
            ),
          );
          Navigator.of(context).pop(true); // Return true to indicate success
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Invoice generated but failed to send to customer'),
              backgroundColor: Colors.orange,
            ),
          );
        }
      } else {
        throw Exception('Failed to generate invoice');
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error generating invoice: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      setState(() => _isGenerating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[50],
      appBar: AppBar(
        backgroundColor: const Color.fromARGB(255, 176, 12, 1),
        title: const Text(
          'Generate Invoice',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: _isGenerating
          ? const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircularProgressIndicator(color: Color.fromARGB(255, 176, 12, 1)),
                  SizedBox(height: 16),
                  Text('Generating invoice...'),
                ],
              ),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Job Info Card
                  _JobInfoCard(jobDetails: widget.jobDetails),
                  
                  const SizedBox(height: 20),
                  
                  // Shop Services Dropdown - Add services quickly
                  if (!_isLoadingServices && _shopServices.isNotEmpty)
                    Card(
                      elevation: 2,
                      color: const Color.fromARGB(255, 255, 245, 245),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(
                          color: Color.fromARGB(255, 176, 12, 1),
                          width: 1,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(
                                  Icons.build_circle,
                                  color: Color.fromARGB(255, 176, 12, 1),
                                  size: 24,
                                ),
                                const SizedBox(width: 8),
                                const Text(
                                  'Quick Add Shop Services',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: Color.fromARGB(255, 176, 12, 1),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'Select a service to automatically add it to the invoice',
                              style: TextStyle(
                                fontSize: 14,
                                color: Colors.black87,
                              ),
                            ),
                            const SizedBox(height: 12),
                            DropdownButtonFormField<Map<String, dynamic>>(
                              decoration: InputDecoration(
                                labelText: 'Select Service',
                                hintText: 'Choose a service from your shop',
                                prefixIcon: const Icon(
                                  Icons.medical_services,
                                  color: Color.fromARGB(255, 176, 12, 1),
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: const BorderSide(
                                    color: Color.fromARGB(255, 176, 12, 1),
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  borderSide: const BorderSide(
                                    color: Color.fromARGB(255, 176, 12, 1),
                                    width: 2,
                                  ),
                                ),
                                filled: true,
                                fillColor: Colors.white,
                              ),
                              items: _shopServices.map((service) {
                                // Use custom_price if available, otherwise base_price
                                final displayPrice = service['custom_price'] ?? service['base_price'] ?? 0;
                                
                                return DropdownMenuItem<Map<String, dynamic>>(
                                  value: service,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        service['service_name'] ?? 'Unknown Service',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 15,
                                        ),
                                      ),
                                      Text(
                                        '₱${(displayPrice as num).toStringAsFixed(2)}',
                                        style: const TextStyle(
                                          color: Color.fromARGB(255, 176, 12, 1),
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }).toList(),
                              onChanged: (service) {
                                if (service != null) {
                                  _addServiceFromShop(service);
                                }
                              },
                              hint: const Text('Tap to select a service'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  
                  if (_isLoadingServices)
                    Card(
                      elevation: 2,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.all(16),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color.fromARGB(255, 176, 12, 1),
                              ),
                            ),
                            SizedBox(width: 12),
                            Text('Loading shop services...'),
                          ],
                        ),
                      ),
                    ),
                  
                  const SizedBox(height: 20),
                  
                  // Selected Services Section
                  if (_items.isNotEmpty)
                    Card(
                      elevation: 2,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Selected Services',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 16),
                            
                            // Selected Services List (Read-only, just show with delete option)
                            ListView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: _items.length,
                              itemBuilder: (context, index) {
                                final item = _items[index];
                                return Card(
                                  margin: const EdgeInsets.only(bottom: 12),
                                  color: Colors.grey[50],
                                  child: ListTile(
                                    leading: const Icon(
                                      Icons.check_circle,
                                      color: Color.fromARGB(255, 176, 12, 1),
                                    ),
                                    title: Text(
                                      item.descriptionController.text,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    subtitle: Text(
                                      'Quantity: ${item.quantityController.text}',
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          '₱${item.total.toStringAsFixed(2)}',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: Color.fromARGB(255, 176, 12, 1),
                                            fontSize: 16,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        IconButton(
                                          onPressed: () => _removeItem(index),
                                          icon: const Icon(Icons.delete, color: Colors.red),
                                          iconSize: 20,
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  
                  // Empty state message when no services selected
                  if (_items.isEmpty && !_isLoadingServices)
                    Card(
                      elevation: 2,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          children: [
                            Icon(
                              Icons.info_outline,
                              size: 48,
                              color: Colors.grey[400],
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'No services selected yet',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: Colors.grey[700],
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Use the dropdown above to select shop services',
                              style: TextStyle(
                                fontSize: 14,
                                color: Colors.grey[600],
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  
                  const SizedBox(height: 20),
                  
                  // Notes Section
                  Card(
                    elevation: 2,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Additional Notes',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _notesController,
                            maxLines: 3,
                            decoration: InputDecoration(
                              hintText: 'Add any additional notes or recommendations...',
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8),
                                borderSide: const BorderSide(
                                  color: Color.fromARGB(255, 176, 12, 1),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  
                  const SizedBox(height: 20),
                  
                  // Invoice Summary
                  Card(
                    elevation: 2,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Invoice Summary',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 16),
                          _SummaryRow('Subtotal:', '₱${_subtotal.toStringAsFixed(2)}'),
                          const Divider(),
                          _SummaryRow(
                            'Total:',
                            '₱${_total.toStringAsFixed(2)}',
                            isTotal: true,
                          ),
                        ],
                      ),
                    ),
                  ),
                  
                  const SizedBox(height: 30),
                  
                  // Generate Invoice Button
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _generateInvoice,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color.fromARGB(255, 176, 12, 1),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'Generate & Send Invoice',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _JobInfoCard extends StatelessWidget {
  final Map<String, dynamic> jobDetails;

  const _JobInfoCard({required this.jobDetails});

  @override
  Widget build(BuildContext context) {
    final customer = jobDetails['customer'] ?? {};
    final customerName = '${customer['first_name'] ?? ''} ${customer['last_name'] ?? ''}'.trim();
    final vehicle = jobDetails['vehicle'] ?? {};
    
    // Format vehicle info
    String vehicleInfo = 'Unknown Vehicle';
    if (vehicle.isNotEmpty) {
      final brand = vehicle['brand_name'] ?? '';
      final model = vehicle['model_name'] ?? '';
      final plate = vehicle['plate_number'] ?? '';
      vehicleInfo = '$brand $model - $plate';
    }

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Job Details',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(Icons.build, size: 18, color: Colors.grey),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Service: ${jobDetails['service_type'] ?? 'Unknown'}'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.person, size: 18, color: Colors.grey),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Customer: ${customerName.isNotEmpty ? customerName : 'Unknown'}'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.directions_car, size: 18, color: Colors.grey),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Vehicle: $vehicleInfo'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.location_on, size: 18, color: Colors.grey),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Location: ${jobDetails['pickup_address'] ?? 'Unknown'}'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  final String label;
  final String value;
  final bool isTotal;

  const _SummaryRow(this.label, this.value, {this.isTotal = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: isTotal ? 18 : 16,
              fontWeight: isTotal ? FontWeight.bold : FontWeight.normal,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: isTotal ? 18 : 16,
              fontWeight: isTotal ? FontWeight.bold : FontWeight.normal,
              color: isTotal ? const Color.fromARGB(255, 176, 12, 1) : null,
            ),
          ),
        ],
      ),
    );
  }
}

class InvoiceItemForm {
  final TextEditingController descriptionController = TextEditingController();
  final TextEditingController quantityController = TextEditingController(text: '1');
  final TextEditingController unitPriceController = TextEditingController();
  String selectedType = 'labor';

  InvoiceItemForm() {
    // Set up defaults for labor
    if (selectedType == 'labor') {
      quantityController.text = '1';
      descriptionController.text = 'Labor Service';
    }
  }

  double get total {
    final qty = int.tryParse(quantityController.text) ?? 0;
    final price = double.tryParse(unitPriceController.text) ?? 0.0;
    return qty * price;
  }

  bool get isValid {
    return descriptionController.text.trim().isNotEmpty &&
           quantityController.text.trim().isNotEmpty &&
           unitPriceController.text.trim().isNotEmpty &&
           int.tryParse(quantityController.text) != null &&
           double.tryParse(unitPriceController.text) != null;
  }

  void dispose() {
    descriptionController.dispose();
    quantityController.dispose();
    unitPriceController.dispose();
  }
}










