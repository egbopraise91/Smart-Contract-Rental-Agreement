# 🏠 Smart Contract Rental Agreement

A decentralized rental agreement system built on the Stacks blockchain using Clarity smart contracts. This contract enables landlords and tenants to create, manage, and enforce rental agreements with automated payments, security deposits, and violation tracking.

## ✨ Features

- 📝 **Create Rental Agreements**: Landlords can create on-chain rental agreements with tenants
- 💰 **Security Deposits**: Automated handling of security deposits with refund mechanisms  
- 🏦 **Monthly Rent Payments**: Time-based rent collection with late fee calculations
- ⚠️ **Violation Tracking**: Report and resolve lease violations with penalty enforcement
- ⏰ **Agreement Termination**: Support for both natural expiration and early termination
- 📈 **Agreement Extensions**: Landlords can extend lease duration
- 🔍 **Status Monitoring**: Real-time agreement status and payment tracking

## 🚀 Getting Started

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) installed
- STX tokens for testing transactions

### Installation

1. Clone this repository
2. Navigate to the project directory
3. Deploy the contract using Clarinet

```bash
clarinet deploy
```

## 📖 Usage Guide

### For Landlords 🏘️

#### 1. Create a Rental Agreement
```clarity
(contract-call? .Smart-Contract-Rental-Agreement create-rental-agreement 
  'ST1TENANT-ADDRESS 
  u1000000  ;; Monthly rent in microSTX (1 STX)
  u2000000  ;; Security deposit in microSTX (2 STX)  
  u52560)   ;; Duration in blocks (~1 year)
```

#### 2. Report Violations
```clarity
(contract-call? .Smart-Contract-Rental-Agreement report-violation 
  u1                    ;; Agreement ID
  "noise-complaint"     ;; Violation type
  u500000)             ;; Penalty amount in microSTX
```

#### 3. Extend Agreement
```clarity
(contract-call? .Smart-Contract-Rental-Agreement extend-agreement 
  u1      ;; Agreement ID
  u26280) ;; Additional blocks (~6 months)
```

### For Tenants 🏡

#### 1. Pay Security Deposit
```clarity
(contract-call? .Smart-Contract-Rental-Agreement pay-security-deposit u1)
```

#### 2. Pay Monthly Rent
```clarity
(contract-call? .Smart-Contract-Rental-Agreement pay-monthly-rent 
  u1  ;; Agreement ID
  u1) ;; Period number (1 = first month, 2 = second month, etc.)
```

#### 3. Resolve Violations
```clarity
(contract-call? .Smart-Contract-Rental-Agreement resolve-violation 
  u1     ;; Agreement ID
  u1     ;; Violation ID
  true)  ;; Pay penalty (true/false)
```

#### 4. Terminate Agreement Early
```clarity
(contract-call? .Smart-Contract-Rental-Agreement terminate-agreement 
  u1    ;; Agreement ID
  true) ;; Early termination flag
```
